# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

require_relative "errors"
require_relative "syntax"
require_relative "findings"
require_relative "store"
require_relative "plan"

module Strata
  # One check of a database (LANGUAGE.md R49 to R52): the stated rows are
  # stored, then the nodes run in the program's order, each to its fixed
  # point and then checked against its declarations, then the
  # constraints. call returns the report and the tables. An evaluator is
  # used once; it raises only LimitError (R60). The chains it runs are
  # compiled on their first use and kept in the program's plans, shared
  # with every other check of the program, so compile_rule and
  # compile_constraint read only the program; the check's tables and
  # budget reach a chain through its run's Plan::Context, and its leaf
  # through the run as well.
  #
  # store is the table class, a seam for tests that replace it.
  class Evaluator
    def initialize(program, stated, limits:, store: Table)
      @program = program
      @budget = Budget.new(limits)
      @tables = program.relations.transform_values { store.new(_1) }
      @context = Plan::Context.of(@tables, @budget)
      @stated = stated
      @findings = []
      @unclean = {}
      @skipped = []
      @stated_at = {}
      @origin = Hash.new { |origins, name| origins[name] = {} }
      @pending = Hash.new { |pending, table| pending[table] = {} }
      @domains = {}
    end

    def call
      @stated.each { state(_1) }
      @program.nodes.each { node(_1) }
      @program.constraints.each_with_index { constraint(_1, _2) }
      findings = @findings.sort_by(&:first).map(&:last).freeze
      [Report.new(findings:, skipped: @skipped.sort.freeze), @tables]
    end

    # The relations a body reads: its atoms, negated atoms and the atoms
    # inside its aggregates' braces.
    def self.relations_of(body) =
      body.flat_map do |literal|
        case literal
        in Syntax::Atom[relation:] then [relation]
        in Syntax::Negation[atom:] then [atom.relation]
        in Syntax::Aggregate then relations_of(literal.body)
        else []
        end
      end

    private

    # R22: a row stated again is a Restated finding and makes its relation
    # unclean (R50); it is stored once.
    def state(row)
      values = row.values.map { _1.is_a?(String) ? -_1 : _1 }.freeze
      key = [row.relation, values]
      first = @stated_at[key]
      if first
        report(Restated, at: row.at, row: row_data(row.relation, values), first:)
        @unclean[row.relation] = true
      else
        @stated_at[key] = row.at
        @tables.fetch(row.relation).add(values)
      end
    end

    # R49, R50: a node reading an unclean or skipped relation is skipped;
    # one that fails reports only its Failure and keeps none of the rows
    # its last round derived; any other is checked.
    def node(names)
      own = names.to_h { [_1, true] }
      rules = @program.rules.each_with_index.select { |checked, _| own.key?(checked.statement.head.relation) }
      if reads(names, rules).any? { @unclean.key?(_1) }
        names.each { @unclean[_1] = true }
        @skipped.concat(names)
        return
      end
      failure = catch(Plan::FAIL) do
        fixpoint(rules, own)
        nil
      end
      if failure
        names.each { @unclean[_1] = true }
        return failed(failure)
      end

      names.each { check(@program[_1]) }
      names.each { @unclean[_1] = true } if names.any? { @unclean.key?(_1) }
    end

    def reads(names, rules)
      domains = names.flat_map { |name| @program[name].columns.filter_map { _1.type.relation if _1.type.is_a?(Domain) } }
      [*domains, *rules.flat_map { |checked, _| Evaluator.relations_of(checked.statement.body) }].uniq - names
    end

    # A Failure (R40): what a leaf threw, the Failed and its statement.
    def failed(failure)
      @pending.clear
      report(Failure, at: location_of(failure.statement), operation: failure.failed.operation,
                      operands: failure.failed.operands)
    end

    def location_of(statement) = statement.is_a?(Syntax::Rule) ? statement.head.at : statement.at

    # The semi-naive fixed point of relic specs/design-eval.md: round 0
    # runs the rules that read no relation of the node; then the first
    # delta of each relation of the node is the whole of it, and each round
    # runs a rule's variants. A rule whose positive atoms over the node
    # are m1 to mk, in text order, has k variants: variant i reads mi's
    # delta, the old rows of m1 to mi-1 and all rows of the rest, so each
    # derivation is made exactly once, in the round after its newest row
    # arrived. A variant whose delta or one of whose old views is empty
    # derives nothing and is not run; a variant is compiled the first time
    # it runs. What a round derives is inserted after it, so every view of
    # a round is fixed while it runs.
    def fixpoint(rules, own)
      exits, recursive = rules.partition { |checked, _| member_atoms(checked, own).empty? }
      exits.each { |checked, index| rule_chain(checked, index).() }
      members = own.keys.map { @tables.fetch(_1) }
      flush
      members.each { _1.delta_start = 0 }
      variants = recursive.flat_map { |checked, index| variants(checked, index, own) }
      loop do
        due = variants.select(&:due?)
        break if due.empty?

        due.each { _1.run.() }
        members.each { _1.delta_start = _1.size }
        flush
      end
    end

    # One variant: a lambda running its chain (compiled on the first run),
    # the table it reads the delta of and the tables it reads the old rows
    # of.
    Variant = Data.define(:run, :reads_delta, :reads_old) do
      def due? = reads_delta.delta_start < reads_delta.size && reads_old.all? { _1.delta_start.positive? }
    end

    def member_atoms(checked, own) =
      checked.statement.body.grep(Syntax::Atom).each_with_index.select { |atom, _| own.key?(atom.relation) }.map(&:last)

    def variants(checked, index, own)
      members = member_atoms(checked, own)
      atoms = checked.statement.body.grep(Syntax::Atom)
      members.each_with_index.map do |delta, position|
        olds = members.take(position)
        views = { delta => :delta, **olds.to_h { [_1, :old] } }
        Variant.new(run: lazily { rule_chain(checked, index, views:) },
                    reads_delta: @tables.fetch(atoms[delta].relation),
                    reads_old: olds.map { @tables.fetch(atoms[_1].relation) })
      end
    end

    # A lambda that builds a runner on its first call and runs it on
    # every call.
    def lazily(&build)
      runner = nil
      -> { (runner ||= build.()).() }
    end

    # A lambda running one rule (or variant) in this check, gathering what
    # it derives; the chain is the program's, compiled once and run in
    # every round. The rule's index and the views name the chain. A
    # failing binding throws Plan::FAIL with a Plan::Thrown.
    def rule_chain(checked, index, views: {})
      plan, chain, head = @program.plans.fetch([:rule, index, views]) { compile_rule(checked, views:) }.deconstruct
      table = @tables.fetch(checked.statement.head.relation)
      leaf = lambda do |b, failed|
        plan.fail(failed) if failed
        values = head.map { _1.(b) }
        failure = values.find { _1.is_a?(Failed) }
        plan.fail(failure) if failure
        derived(table, values.freeze, index)
      end
      -> { plan.run(chain, context: @context, leaf:) }
    end

    # A plan, its chain and, for a rule, the head's column values in
    # column order. The plan is frozen once compiled, so nothing a check
    # does can be kept in it.
    Compiled = Data.define(:plan, :chain, :head)

    def compile_rule(checked, views:)
      plan = Plan.new(checked, relations: @program.relations)
      head = checked.statement.head
      values = @program[head.relation].column_names.map do |column|
        Expressions.compile(head.args.find { _1.column == column }.value, plan.slot_reader)
      end
      Compiled.new(plan:, chain: plan.chain(views:), head: values.freeze).tap { plan.freeze }
    end

    # A derived row: the first rule in statement order deriving it locates
    # it (R51); a new one counts toward the rows limit (R60), charged to
    # the rule at index, and is kept until the round ends.
    def derived(table, values, index)
      origin = @origin[table.relation.name]
      known = origin[values]
      origin[values] = index if known.nil? || index < known
      return if table.include?(values) || @pending[table].key?(values)

      @budget.row(@program.rules.fetch(index).statement)
      @pending[table][values] = true
    end

    def flush
      @pending.each { |table, rows| rows.each_key { table.add(_1) } }
      @pending.clear
    end

    # R20 and R16 to R18 for one relation of a node that did not fail.
    def check(relation)
      table = @tables.fetch(relation.name)
      table.rows.each { fit(relation, _1) }
      bases = relation.columns.to_h { [_1.name, Finding.base(_1)] }.freeze
      relation.clauses.each_with_index { |clause, position| clause(relation, table, clause, position, bases) }
    end

    # A row's findings share its row Data and sort key.
    def fit(relation, values)
      row = nil
      key = nil
      relation.columns.each_with_index do |column, position|
        value = values[position]
        kind = if misfit?(column, value) then Misfit
               elsif column.type.is_a?(Domain) && !domain(column.type.relation).key?(value) then Dangling
               end
        next unless kind

        report(kind, at: row_location(relation.name, values), order: [key ||= Order.row_key(values), position],
                     row: row ||= row_data(relation.name, values), column: column.name)
        @unclean[relation.name] = true
      end
    end

    def misfit?(column, value)
      return true unless value.is_a?(Plan::CLASSES.fetch(column.base))

      column.type.is_a?(Interval) && !(column.type.low..column.type.high).cover?(value)
    end

    def domain(name) = @domains[name] ||= @tables.fetch(name).rows.to_h { [_1.first, true] }

    def row_location(name, values) =
      @stated_at[[name, values]] || location_of(@program.rules.fetch(@origin[name].fetch(values)).statement)

    def clause(relation, table, clause, position, bases)
      columns = clause.key.map { |name| relation.columns.index { _1.name == name } }
      duplicates(relation, table, clause, position, columns, bases) if %i[lone one].include?(clause.word)
      missing(relation, table, clause, position, bases) if %i[some one].include?(clause.word)
    end

    def duplicates(relation, table, clause, position, columns, bases)
      table.rows.group_by { _1.values_at(*columns) }.each do |key, rows|
        next if rows.size < 2

        report(Duplicate, at: relation.at, order: [position, Order.row_key(key)], bases:, relation: relation.name,
                          key: clause.key.zip(key).to_h, rows: Order.sort_rows(rows).map { row_data(relation.name, _1) })
        @unclean[relation.name] = true
      end
    end

    def missing(relation, table, clause, position, bases)
      if clause.key.empty?
        return unless table.size.zero?

        values = [[]]
      else
        column = relation.columns.index { _1.name == clause.key.first }
        held = table.rows.to_h { [_1[column], true] }
        values = domain(relation.columns[column].type.relation).keys.reject { held.key?(_1) }.map { [_1] }
      end
      values.each do |key|
        report(Missing, at: relation.at, order: [position, Order.row_key(key)], bases:, relation: relation.name,
                        key: clause.key.zip(key).to_h)
        @unclean[relation.name] = true
      end
    end

    # R47, R48: one Violation for each distinct combination of the
    # constraint's variables, with the least combination of rows giving
    # it. The chain is the program's, compiled once (constraint index).
    def constraint(checked, index)
      forbid = checked.statement
      if Evaluator.relations_of(forbid.body).any? { @unclean.key?(_1) }
        @skipped << forbid.label
        return
      end
      plan, chain, = @program.plans.fetch([:constraint, index]) { compile_constraint(checked) }.deconstruct
      names = forbid.body.flat_map { _1.is_a?(Syntax::Aggregate) ? [_1.result.name] : Syntax.variables(_1) }.uniq
      slots = names.map { plan.slot(_1) }
      row_slots = plan.row_slots
      found = {}
      leaf = lambda do |b, failed|
        plan.fail(failed) if failed
        values = slots.map { b[_1] }
        rows = row_slots.map { b[_1] }
        known = found[values]
        found[values] = rows if known.nil? || (rows_key(rows) <=> rows_key(known)).negative?
      end
      failure = catch(Plan::FAIL) do
        plan.run(chain, context: @context, leaf:)
        nil
      end
      return failed(failure) if failure

      bases = names.to_h { [_1, binding_base(forbid, _1)] }.freeze
      found.each { |values, rows| violation(forbid, names, values, rows, bases) }
    end

    def compile_constraint(checked)
      plan = Plan.new(checked, relations: @program.relations)
      Compiled.new(plan:, chain: plan.chain, head: nil).tap { plan.freeze }
    end

    def rows_key(rows) = rows.map { Order.row_key(_1) }

    def violation(forbid, names, values, rows, bases)
      atoms = forbid.body.grep(Syntax::Atom)
      report(Violation, at: forbid.at, order: Order.row_key(values), bases:, label: forbid.label,
                        bindings: names.zip(values).to_h, rows: atoms.zip(rows).map { |atom, row| row_data(atom.relation, row) })
    end

    # R61: a binding prints in the base of the first column its variable
    # fills in the constraint's text, else in decimal.
    def binding_base(forbid, name)
      atoms = forbid.body.flat_map do |literal|
        case literal
        in Syntax::Atom then [literal]
        in Syntax::Negation[atom:] then [atom]
        in Syntax::Aggregate then literal.body.filter_map { _1.is_a?(Syntax::Negation) ? _1.atom : (_1 if _1.is_a?(Syntax::Atom)) }
        else []
        end
      end
      variable = Syntax::Var.new(name:)
      column = atoms.lazy.filter_map do |atom|
        arg = atom.args.find { _1.value == variable }
        @program[atom.relation].find_column(arg.column) if arg
      end.first
      column ? Finding.base(column) : :dec
    end

    # Findings, sorted by R52: location (source, line, column), kind, then
    # the kind's own order. Its lists and hashes are frozen, as the
    # finding is.
    def report(kind, at:, order: [], **members)
      frozen = members.transform_values { _1.is_a?(Array) || _1.is_a?(Hash) ? _1.freeze : _1 }
      @findings << [[at.source, at.line, at.column, FINDING_KINDS.index(kind), order], kind.new(location: at, **frozen)]
    end

    def row_data(name, values)
      relation = @program[name]
      relation.row.new(**relation.column_names.zip(values).to_h)
    end
  end
end
