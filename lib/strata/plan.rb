# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

require_relative "errors"
require_relative "syntax"
require_relative "declarations"

module Strata
  # An operation that failed (R39): its name and its operand values.
  Failed = Data.define(:operation, :operands)

  # Expressions (R33 to R39) compiled to lambdas from a binding's slots to
  # a value or a Failed. An operation reading a Failed gives that Failed.
  module Expressions
    LIMIT = 2**64
    MAX_STRING = 65_536
    TEXT = %i[length cat substr index lower upper].freeze
    TEXT_STEP = 64

    module_function

    # node's lambda; slot maps a variable's name to its slot.
    def compile(node, slot, budget)
      case node
      in Syntax::Const[value:]
        constant = value.is_a?(String) ? -value : value
        ->(_) { constant }
      in Syntax::Var[name:]
        index = slot.(name)
        ->(b) { b[index] }
      in Syntax::Paren[expression:] then compile(expression, slot, budget)
      in Syntax::Neg[operand:]
        inner = compile(operand, slot, budget)
        ->(b) { (value = inner.(b)).is_a?(Failed) ? value : -value }
      in Syntax::Binary[op:, left:, right:] then operation(op, [left, right], slot, budget)
      in Syntax::Call[function:, args:] then operation(function, args, slot, budget)
      end
    end

    # A comparison's lambda (R32): true, false or a Failed.
    def comparison(node, slot, budget)
      left = compile(node.left, slot, budget)
      right = compile(node.right, slot, budget)
      compare = COMPARISONS.fetch(node.op)
      lambda do |b|
        a = left.(b)
        c = right.(b)
        next a if a.is_a?(Failed)
        next c if c.is_a?(Failed)

        compare.(a, c)
      end
    end

    def operation(name, args, slot, budget)
      function = FUNCTIONS.fetch(name)
      operands = args.map { compile(_1, slot, budget) }
      text = TEXT.include?(name)
      lambda do |b|
        values = operands.map { _1.(b) }
        failed = values.find { _1.is_a?(Failed) }
        next failed if failed

        budget.step(SEARCH_COST.fetch(name).(*values)) if SEARCH_COST.key?(name)
        result = function.(*values)
        budget.step(text_steps(values, result)) if text
        result.nil? ? Failed.new(operation: name, operands: values.freeze) : result
      end
    end

    # R60: one step for every full 64 bytes a text function reads or writes.
    def text_steps(values, result) =
      [*values, result].sum { _1.is_a?(String) ? _1.bytesize : 0 } / TEXT_STEP

    # Charged before the call: a substring search can take time in the
    # product of the two lengths.
    SEARCH_COST = { index: ->(s, t) { s.bytesize * t.bytesize / (TEXT_STEP * TEXT_STEP) } }.freeze

    def fit(value) = (value if value.abs < LIMIT)

    # R34: truncating division; its magnitude is at most the dividend's.
    def quotient(a, b) = (a.negative? == b.negative? ? 1 : -1) * (a.abs / b.abs)

    # R35: the checks come before the shift, so no count makes it slow.
    def shift_left(a, n)
      return nil if a.negative? || n.negative?
      return 0 if a.zero?

      fit(a << n) if n < 64
    end

    # R37: the characters at positions p to p + n - 1 that exist.
    def substring(text, p, n)
      first = [p, 1].max
      last = [p + n - 1, text.length].min
      last < first ? "" : -text[first - 1, last - first + 1]
    end

    # Each function gives its result, or nil when it fails (R39).
    FUNCTIONS = {
      "+": ->(a, b) { fit(a + b) },
      "-": ->(a, b) { fit(a - b) },
      "*": ->(a, b) { fit(a * b) },
      "/": ->(a, b) { quotient(a, b) unless b.zero? },
      mod: ->(a, b) { a.remainder(b) unless b.zero? },
      band: ->(a, b) { a & b unless a.negative? || b.negative? },
      shl: ->(a, n) { shift_left(a, n) },
      shr: ->(a, n) { (n >= 64 ? 0 : a >> n) unless a.negative? || n.negative? },
      min: ->(a, b) { (a <=> b) <= 0 ? a : b },
      max: ->(a, b) { (a <=> b) >= 0 ? a : b },
      length: ->(s) { s.length },
      cat: ->(*parts) { -parts.join if parts.sum(&:bytesize) <= MAX_STRING },
      substr: ->(s, p, n) { substring(s, p, n) },
      index: ->(s, t) { s.index(t)&.+(1) || 0 },
      lower: ->(s) { -s.tr("A-Z", "a-z") },
      upper: ->(s) { -s.tr("a-z", "A-Z") }
    }.freeze

    COMPARISONS = {
      "=": ->(a, b) { a == b },
      "!=": ->(a, b) { a != b },
      "<": ->(a, b) { (a <=> b).negative? },
      "<=": ->(a, b) { (a <=> b) <= 0 },
      ">": ->(a, b) { (a <=> b).positive? },
      ">=": ->(a, b) { (a <=> b) >= 0 }
    }.freeze
  end

  # One checked body compiled to a chain of lambdas over numbered slots
  # (docs/design.md section 7.2): one step per literal, each calling
  # the rest of the chain once for every binding it lets through, with the
  # binding's slots and its failure so far (nil, or the first Failed met).
  # The leaf a caller gives receives every binding the positive atoms
  # outside braces produce that no literal made false (R40); a failed one
  # arrives with its Failed. Nothing is generated as source text.
  #
  # Slots: one per variable (Checked#types' keys), then one per positive
  # atom outside braces holding the row it matched (for a violation's
  # rows, R48), then one holding the fold an aggregate is running.
  #
  # Order: the positive atoms come first, each next one the atom with the
  # most columns bound by constants or earlier atoms (relic
  # specs/design-planning.md in its simplest form; text order breaks
  # ties), then the other literals, each once the variables it reads are
  # bound. R60 counts a step for every combination of rows of the positive
  # atoms whether or not the other literals hold, so the literals never
  # prune the join. A false literal drops a binding and a failure only
  # marks it (R40), so their order changes no result; the join order
  # changes only the cost, and so whether a limit is crossed (R60).
  class Plan
    FAIL = Object.new.freeze
    EMPTY = Object.new.freeze

    # What a failing binding throws to FAIL: its Failed and the rule or
    # constraint it belongs to.
    Thrown = Data.define(:failed, :statement)

    # Access of an atom (see access).
    # never is true when a constant lies outside its column's interval,
    # so the atom matches no row (R30).
    Access = Data.define(:table, :positions, :readers, :binds, :repeats, :never)
    CLASSES = { integer: Integer, symbol: Symbol, string: String }.freeze

    attr_reader :width

    def initialize(checked, tables:, budget:)
      @checked = checked
      @tables = tables
      @budget = budget
      body = checked.statement.body
      @slots = checked.types.keys.each_with_index.to_h
      @outer = checked.types.keys.reject { _1.is_a?(Array) }.to_h { [_1, true] }
      @atoms = body.grep(Syntax::Atom)
      @others = body.reject { _1.is_a?(Syntax::Atom) }
      @aggregates = body.grep(Syntax::Aggregate)
      @assigns = checked.binders.each_with_object({}.compare_by_identity) { |(name, literal), map| map[literal] = name }
      @fold_slot = @slots.size + @atoms.size
      @width = @fold_slot + 1
    end

    # The slot of an outer variable, and the slots of the rows the
    # positive atoms outside braces matched, in text order.
    def slot(name) = @slots.fetch(name)
    def row_slots = (0...@atoms.size).map { @slots.size + _1 }
    def slot_reader = method(:slot)

    # The chain ending in leaf. views maps the index of a positive atom
    # outside braces to :old or :delta (default :all); first is the index of
    # the atom to run first, as the delta atom of a semi-naive variant is.
    def chain(leaf, views: {}, first: nil)
      steps = schedule(@atoms.each_with_index.to_a, @others, scope: nil, bound: {}, first:)
      steps.reverse.reduce(leaf) { |rest, step| compile_step(step, rest, views) }
    end

    # Runs a chain over fresh slots.
    def run(chain) = chain.(Array.new(@width), nil)

    # Ends the rule's node or the constraint with a Failure (R40).
    def fail(failed) = throw(FAIL, Thrown.new(failed:, statement: @checked.statement))

    private

    # Keys and readiness (R42): an outer name is its own key; a name local
    # to the aggregate at index scope is [scope, name].
    def key(name, scope) = scope.nil? || @outer.key?(name) ? name : [scope, name]

    def shared(aggregate) =
      [*aggregate.body.flat_map { Syntax.variables(_1) }, *aggregate.of&.name].select { @outer.key?(_1) }.uniq

    def reads(literal, scope)
      case literal
      in Syntax::Comparison if @assigns.key?(literal) then Syntax.variables(literal.right)
      in Syntax::Comparison | Syntax::Negation then Syntax.variables(literal).map { key(_1, scope) }
      in Syntax::Aggregate if @assigns.key?(literal) then shared(literal)
      in Syntax::Aggregate then [*shared(literal), literal.result.name]
      end
    end

    # The steps: every atom, then every other literal, an assignment
    # after the assignments it reads (R29).
    def schedule(atoms, literals, scope:, bound:, first:)
      bound = bound.dup
      steps = []
      remaining = atoms.dup
      until remaining.empty?
        pick = (first && remaining.index { _1.last == first }) || best(remaining, bound, scope)
        atom, index = remaining.delete_at(pick)
        steps << [:scan, atom, index, bound.dup, scope]
        Syntax.variables(atom).each { bound[key(_1, scope)] = true }
      end
      pending = literals.dup
      while (index = pending.index { |literal| reads(literal, scope).all? { bound.key?(_1) } })
        literal = pending.delete_at(index)
        name = scope.nil? && @assigns[literal]
        bound[name] = true if name
        steps << (name ? [:assign, name, literal] : [:filter, literal, scope])
      end
      raise Error, "a literal of #{@checked.statement.at} reads a variable nothing binds" unless pending.empty?

      steps
    end

    def best(atoms, bound, scope)
      bound_columns = lambda do |atom|
        atom.args.count { _1.value.is_a?(Syntax::Const) || bound.key?(key(_1.value.name, scope)) }
      end
      atoms.each_with_index.max_by { |(atom, _), position| [bound_columns.(atom), -position] }.last
    end

    def compile_step(step, rest, views)
      case step
      in [:scan, atom, index, bound, scope]
        scan(atom, bound, scope, views.fetch(index, :all), rest, (row_slots[index] if scope.nil?))
      in [:filter, literal, scope] then filter(test(literal, scope), rest)
      in [:assign, name, literal] then assign(slot(name), value(literal), rest)
      end
    end

    def filter(test, rest)
      lambda do |b, failed|
        result = test.(b)
        next if result == false

        rest.(b, result.is_a?(Failed) ? failed || result : failed)
      end
    end

    def assign(slot, value, rest)
      lambda do |b, failed|
        result = value.(b)
        next if result.equal?(EMPTY)

        b[slot] = result
        rest.(b, result.is_a?(Failed) ? failed || result : failed)
      end
    end

    def test(literal, scope)
      case literal
      in Syntax::Comparison then Expressions.comparison(literal, ->(name) { slot(key(name, scope)) }, @budget)
      in Syntax::Negation[atom:] then negation(atom, scope)
      in Syntax::Aggregate then aggregate_test(literal)
      end
    end

    def value(literal)
      case literal
      in Syntax::Comparison[right:] then Expressions.compile(right, slot_reader, @budget)
      in Syntax::Aggregate then fold(literal)
      end
    end

    # The columns an atom reads from constants and bound variables, in
    # column order, each with a lambda giving its value; and the columns
    # that bind a variable, or repeat one the atom itself binds.
    def access(atom, bound, scope)
      table = @tables.fetch(atom.relation)
      position = table.relation.columns.each_with_index.to_h { [_1.name, _2] }
      keys = []
      binds = []
      repeats = []
      fresh = {}
      never = false
      atom.args.each do |arg|
        column = position.fetch(arg.column)
        case arg.value
        in Syntax::Const[value:]
          type = table.relation.columns[column].type
          never ||= type.is_a?(Interval) && !(type.low..type.high).cover?(value)
          constant = value.is_a?(String) ? -value : value
          keys << [column, ->(_) { constant }]
        in Syntax::Var[name:]
          k = key(name, scope)
          if bound.key?(k) then keys << [column, reader(slot(k))]
          elsif fresh.key?(k) then repeats << [column, fresh[k]]
          else
            fresh[k] = column
            binds << [column, slot(k), CLASSES.fetch(@checked.types.fetch(k))]
          end
        end
      end
      keys.sort_by!(&:first)
      Access.new(table:, positions: keys.map(&:first).freeze, readers: keys.map(&:last), binds:, repeats:, never:)
    end

    def reader(index) = ->(b) { b[index] }

    # A positive atom: each candidate row of its view that its bound
    # columns select costs a step (R60); a row binds the atom's variables
    # when its repeated columns agree and each value has its variable's
    # base type (a misfit row binds nothing, R20).
    def scan(atom, bound, scope, view, rest, row_slot)
      access = access(atom, bound, scope)
      table, positions, readers, binds, repeats, never = access.deconstruct
      return ->(_, _) {} if never

      whole = positions.size == table.relation.columns.size
      budget = @budget
      visit = lambda do |b, failed, values|
        budget.step
        next unless repeats.all? { |p, q| values[p] == values[q] }
        next unless binds.all? { |p, _, type| values[p].is_a?(type) }

        binds.each { |p, s, _| b[s] = values[p] }
        b[row_slot] = values if row_slot
        rest.(b, failed)
      end
      lambda do |b, failed|
        lo, hi = range(table, view)
        if positions.empty? then table.each_in(lo, hi) { visit.(b, failed, _1) }
        else
          key = readers.map { _1.(b) }
          budget.hashing(key)
          if whole
            id = table.id(key)
            visit.(b, failed, table.rows[id]) if id && id >= lo && id < hi
          else table.each_in(lo, hi, table.lookup(positions, key)) { visit.(b, failed, _1) }
          end
        end
      end
    end

    def range(table, view)
      case view
      in :all then [0, table.size]
      in :old then [0, table.delta_start]
      in :delta then [table.delta_start, table.size]
      end
    end

    # R31: true when no row holds the atom's values; its relation is
    # complete, so the whole of it is read.
    def negation(atom, scope)
      all_bound = Syntax.variables(atom).to_h { [key(_1, scope), true] }
      table, positions, readers, _, _, never = access(atom, all_bound, scope).deconstruct
      budget = @budget
      lambda do |b|
        values = readers.map { _1.(b) }
        failed = values.find { _1.is_a?(Failed) }
        next failed if failed

        next true if never

        budget.step
        budget.hashing(values)
        positions.empty? ? table.size.zero? : table.lookup(positions, values).empty?
      end
    end

    # An aggregate whose result variable another literal binds tests that
    # the result equals it (R41).
    def aggregate_test(aggregate)
      result = fold(aggregate)
      target = slot(aggregate.result.name)
      lambda do |b|
        value = result.(b)
        case value
        in Failed then value
        else !value.equal?(EMPTY) && value == b[target]
        end
      end
    end

    # R43: the fold over the braces' solutions under the shared variables'
    # values, computed once for each combination of them: everything the
    # braces read is complete (R45), so the result is kept, at a cell. A failing
    # inner binding fails the whole fold; min and max over no solutions
    # give EMPTY, which drops the outer binding.
    def fold(aggregate)
      scope = @aggregates.index { _1.equal?(aggregate) }
      shared = shared(aggregate)
      shared_slots = shared.map { slot(_1) }
      x = aggregate.of && slot(key(aggregate.of.name, scope))
      fold_slot = @fold_slot
      inner_fail = Object.new.freeze
      leaf = ->(b, failed) { failed ? throw(inner_fail, failed) : b[fold_slot].add(x && b[x]) }
      atoms = aggregate.body.grep(Syntax::Atom).map { [_1, nil] }
      literals = aggregate.body.reject { _1.is_a?(Syntax::Atom) }
      steps = schedule(atoms, literals, scope:, bound: shared.to_h { [_1, true] }, first: nil)
      inner = steps.reverse.reduce(leaf) { |rest, step| compile_step(step, rest, {}) }
      kind = aggregate.kind
      budget = @budget
      memo = {}
      lambda do |b|
        values = shared_slots.map { b[_1] }
        failed = values.find { _1.is_a?(Failed) }
        next failed if failed

        budget.hashing(values)
        memo.fetch(values) do
          budget.cells(1)
          b[fold_slot] = Fold.new(kind)
          memo[values] = catch(inner_fail) do
            inner.(b, nil)
            b[fold_slot].result
          end
        end
      end
    end

    # The running value of one fold.
    class Fold
      def initialize(kind)
        @kind = kind
        @count = 0
        @total = 0
        @best = nil
      end

      def add(x)
        @count += 1
        case @kind
        in :count then nil
        in :sum then @total += x
        in :min then @best = x if @best.nil? || (x <=> @best).negative?
        in :max then @best = x if @best.nil? || (x <=> @best).positive?
        end
      end

      def result
        case @kind
        in :count then @count
        in :sum then @total.abs < Expressions::LIMIT ? @total : Failed.new(operation: :sum, operands: [@total].freeze)
        in :min | :max then @best.nil? ? EMPTY : @best
        end
      end
    end
  end
end
