# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Properties of Strata's evaluation (docs/design.md section 9), on
# random safe, stratified programs: the semi-naive evaluator agrees with a
# naive one, index lookups agree with scans, and shuffling statements and
# body literals changes neither the rows nor the findings. Each property
# has its seeded failure: an evaluator dropping a delta join, an index
# omitting a row, an unguarded division by a zero. The generator's seed is
# printed with every failure; STRATA_SEED repeats a run.

require "minitest/autorun"
require_relative "../lib/strata"
require_relative "program_generator"

# A test-only evaluator that reruns every rule of a node against all its
# rows until nothing changes: the naive fixed point.
class StrataNaiveEvaluator < Strata::Evaluator
  private

  def fixpoint(node)
    chains = node.rules.map do |index|
      runner(Strata::Compile.rule(@program.rules.fetch(index), index:, relations: @program.relations))
    end
    tables = node.relations.map { @tables.fetch(_1) }
    loop do
      before = tables.sum(&:size)
      chains.each(&:call)
      flush
      break if tables.sum(&:size) == before
    end
  end
end

# A test-only evaluator that drops the last variant of each rule with two
# or more atoms over its own node: a missed delta join.
class StrataDroppedDeltaEvaluator < Strata::Evaluator
  private

  def variants(...) = super.group_by(&:rule).flat_map { |_, list| list.size > 1 ? list[0..-2] : list }
end

# Counts the plans compiled, each by one Plan.new, so a test can show
# when compiling happens.
module StrataPlanCounter
  class << self
    attr_accessor :count
  end
  self.count = 0

  def new(...)
    StrataPlanCounter.count += 1
    super
  end
end
Strata::Plan.singleton_class.prepend(StrataPlanCounter)

# A table that answers every lookup by scanning its rows.
class StrataScanTable < Strata::Table
  def lookup(positions, key) = rows.each_index.select { rows[_1].values_at(*positions) == key }
  def id(values) = rows.index(values)
end

# A table whose indexes omit its first row.
class StrataLossyTable < Strata::Table
  def lookup(positions, key) = super - [0]
  def id(values) = super.then { _1 == 0 ? nil : _1 }
end

class TestStrataEval < Minitest::Test
  SEED = Integer(ENV.fetch("STRATA_SEED", Random.new_seed % (2**32)))
  PROGRAMS = 40

  def seeds = Array.new(PROGRAMS) { SEED + _1 }

  def statements(seed) = StrataProgramGenerator.new(seed).call

  def database(statements) = Strata.program(text: statements.join("\n")).database

  # Rows of every relation, as sets, and the findings without their
  # locations and the parts text order fixes (R46).
  def outcome(database, evaluator: Strata::Evaluator, store: Strata::Table)
    report, tables = evaluator.new(database.program, database.stated, limits: Strata::Limits.new, store:).call
    rows = tables.transform_values { _1.rows.sort }
    findings = report.findings.map { normal(_1) }.sort_by(&:inspect)
    [rows, findings, report.skipped]
  end

  def normal(finding)
    case finding
    in Strata::Violation then [:violation, finding.label, finding.bindings.sort]
    in Strata::Failure then [:failure]
    in Strata::Restated then [:restated, plain(finding.row)]
    else [finding.class.name, finding.to_h.except(:location).transform_values { plain(_1) }]
    end
  end

  # A row as its relation's name and its columns: row classes of two
  # programs differ.
  def plain(value)
    case value
    in Array then value.map { plain(_1) }
    in Data then [value.class.relation.name, value.to_h]
    else value
    end
  end

  # Only variant 2 of the rule of p finds p(a: 1, b: 7): q(a: 7) arrives
  # in round 1, after p(a: 1, b: 0) was already old.
  LATE_DELTA = ["relation p(a: integer, b: integer).", "relation q(a: integer).", "p(a: 1, b: 0).", "p(a: 7, b: 5).",
                "q(a: y) if p(a: y, b: 5).", "p(a: x, b: y) if p(a: x, b: 0), q(a: y)."].freeze

  # The seeds, and the fixed programs, whose outcome under the evaluator
  # and table given differs from the engine's.
  def disagreeing(evaluator: Strata::Evaluator, store: Strata::Table)
    [*seeds.map { statements(_1) }, LATE_DELTA].each_with_index.reject do |list, _|
      db = database(list)
      outcome(db) == outcome(db, evaluator:, store:)
    end.map(&:last)
  end

  def test_semi_naive_evaluation_equals_naive_evaluation
    assert_empty disagreeing(evaluator: StrataNaiveEvaluator), "seed #{SEED}"
  end

  def test_an_evaluator_dropping_a_delta_join_is_caught
    refute_empty disagreeing(evaluator: StrataDroppedDeltaEvaluator), "seed #{SEED}"
  end

  def test_index_lookups_equal_scans
    assert_empty disagreeing(store: StrataScanTable), "seed #{SEED}"
  end

  def test_an_index_omitting_a_row_is_caught
    refute_empty disagreeing(store: StrataLossyTable), "seed #{SEED}"
  end

  def test_shuffling_statements_and_literals_changes_neither_rows_nor_findings
    failing = seeds.reject do |seed|
      list = statements(seed)
      random = Random.new(seed)
      shuffled = list.shuffle(random:).map { _1.to_s(_1.body&.shuffle(random:)) }
      outcome(database(list)) == outcome(database(shuffled))
    end
    assert_empty failing, "seed #{SEED}"
  end

  # The seeded failure of order independence: a division by a zero in the
  # facts fails in every order, and its guard protects it in every order.
  def test_an_unguarded_division_by_zero_fails_in_every_order
    facts = ["relation e(a: integer, b: integer).", "relation q(a: integer, b: integer).", "e(a: 1, b: 0).", "e(a: 2, b: 5)."]
    literals = ["e(a:, b:)", "c = 10 / b", "a > 0"]
    literals.permutation.each do |order|
      [facts, facts.reverse].each do |head|
        report = Strata.program(text: [*head, "q(a:, b: c) if #{order.join(', ')}."].join("\n")).database.check
        assert_equal [[:/, [10, 0]]], report.findings.map { [_1.operation, _1.operands] }, order.inspect
        guarded = Strata.program(text: [*head, "q(a:, b: c) if #{[*order, 'b != 0'].join(', ')}."].join("\n"))
        assert_equal [{ a: 2, b: 2 }], guarded.database.check!.rows(:q).map(&:to_h)
      end
    end
  end

  def test_the_generator_makes_recursive_negating_folding_dividing_and_typed_programs
    # 1,000 programs, so the rarest shape (about one program in fifty) is
    # missed by a seed with odds near 1e-9.
    text = Array.new(1000) { statements(SEED + _1) }.flatten.join("\n")
    assert_match(/^p0\(a: x, b: y\) if .*p0\(/, text)
    assert_match(/not /, text)
    %w[count sum(w) min(w) max(w)].each { assert_includes text, "n = #{_1} {" }
    assert_match(/ (\/|mod) \(\w - \d\)/, text)
    assert_match(/^relation p\d\(a: (e|p)\d, /, text)
    assert_match(/ (some|one) per a\.$/, text)
    assert_match(/ in (e|p)\d\(a\)\.$/, text)
    assert_match(/ some per \(a, b\), in (e|p)\d\(a, b\)\.$/, text)
    assert_match(/ in (e|p)\d\(b\)\.$/, text)
    assert_match(/ some per \(a, b\), in (e|p)\d\(b, a\)\.$/, text)
  end

  def test_a_row_class_answers_relation_with_its_declaration
    program = Strata.program(text: "relation a(x: integer).\n")
    assert_equal [:x], program[:a].row.relation.column_names
    assert_equal 1, program[:a].row.new(x: 1).x
  end

  def test_a_relations_references_are_its_domain_columns_in_order
    text = "relation d(n: symbol).\nrelation e(n: symbol).\nrelation u(y: e, w: integer, x: d).\n"
    program = Strata.program(text:)
    assert_equal [Strata::Reference.new(columns: [:y], target: :e), Strata::Reference.new(columns: [:x], target: :d)],
                 program[:u].references
    assert_empty program[:d].references
  end

  def test_a_parent_clause_is_a_reference_after_the_domain_columns
    text = "relation d(n: symbol).\nrelation p(a: d, b: integer).\nrelation u(a: d, b: integer, c: d) in p(a, b).\n"
    program = Strata.program(text:)
    assert_equal [Strata::Reference.new(columns: [:a], target: :d), Strata::Reference.new(columns: [:c], target: :d),
                  Strata::Reference.new(columns: %i[a b], target: :p)],
                 program[:u].references
  end

  def test_a_parent_clause_keeps_its_columns_in_the_clause_order
    text = "relation p(a: symbol, b: integer).\nrelation u(w: integer, x: symbol) in p(x, w).\n"
    program = Strata.program(text:)
    assert_equal [Strata::Reference.new(columns: %i[x w], target: :p)], program[:u].references
    assert_equal %i[x w], program[:u].parent.columns
  end

  SCHEMA = <<~'DL'
    relation d(n: symbol).
    relation p(a: d, b: 0..9).
    relation u(a: d, b: integer, c: string) in p(a, b), lone per c, some per (b, a).
    forbid empty if u(c: "").
    forbid wide if u(b:), b > 5.
  DL

  def test_program_relations_is_the_schema_in_declaration_order
    relations = Strata.program(text: SCHEMA).relations
    assert_predicate relations, :frozen?
    assert_equal %i[d p u], relations.keys
    assert_equal :u, relations[:u].name
    assert_nil relations[:p].parent
  end

  def test_the_schema_members_give_columns_clauses_and_parent
    relation = Strata.program(text: SCHEMA)[:u]
    assert_equal [%i[a d symbol], %i[b integer integer], %i[c string string]],
                 relation.columns.map { [_1.name, _1.type.is_a?(Strata::Domain) ? _1.type.relation : _1.type, _1.base] }
    assert_equal [[:lone, [:c]], [:some, %i[b a]]], relation.clauses.map { [_1.word, _1.key] }
    assert_equal [:p, %i[a b]], [relation.parent.relation, relation.parent.columns]
    interval = Strata.program(text: SCHEMA)[:p].columns.last
    assert_equal [0, 9, :integer], [interval.type.low, interval.type.high, interval.base]
  end

  def test_program_constraints_give_their_labels_and_rules_none
    assert_equal %i[empty wide], Strata.program(text: SCHEMA).constraints.map(&:label)
    assert_equal [nil], Strata.program(text: "relation a(x: integer).\nrelation b(x: integer).\nb(x:) if a(x:).\n")
                                .rules.map(&:label)
  end

  # R47: a label may be carried by several constraints, each its own.
  def test_program_constraints_give_a_shared_label_once_for_each_statement
    program = Strata.program(text: "relation a(x: integer).\nforbid f if a(x: 1).\nforbid g if a(x: 2).\n" \
                                   "forbid f if a(x: 3).\n")
    assert_equal %i[f g f], program.constraints.map(&:label)
  end

  # R47, R51, R52: the findings of one label in two unnamed rules texts
  # print the same location and are told apart by their sources.
  def test_one_label_across_two_rules_sources_reports_at_each_source
    findings = Strata.program(text: ["forbid f if 1 = 1.\n", "forbid f if 1 = 1.\n"]).database.check.findings
    assert_equal [[:f, {}, [], "(text):1:1", 0], [:f, {}, [], "(text):1:1", 1]],
                 findings.map { [_1.label, _1.bindings, _1.rows, _1.location.to_s, _1.location.source] }
  end

  def test_a_label_that_names_a_relation_is_refused_naming_the_relation
    assert_match(/\A\(text\):2:1: label task is also the name of the relation task\z/,
                 program_error("relation task(id: symbol).\nforbid task if task(id: :t).\n"))
  end

  def parent_error(clause) =
    program_error("relation p(a: symbol, b: symbol).\nrelation c(a: symbol, b: symbol) #{clause}.\n")

  def program_error(text) = assert_raises(Strata::ProgramError) { Strata.program(text:) }.message

  def test_a_parent_clause_error_names_what_is_wrong
    assert_match(/: the parent clause names no column of c: z: in p\(z\)\z/, parent_error("in p(z)"))
    assert_match(/: the parent clause names no column of c: z: in p\(a, z\)\z/, parent_error("in p(a, z)"))
    assert_match(/: the parent clause names a column twice: b: in p\(b, b\)\z/, parent_error("in p(b, b)"))
    assert_match(/: the parent clause names no column of c: z: in p\(z, z\)\z/, parent_error("in p(z, z)"))
    # A parent of one integer column: each refusal comes before the width
    # and base-type refusals the same clause would also meet.
    narrow = ->(clause) { program_error("relation q(a: integer).\nrelation c(x: symbol) #{clause}.\n") }
    assert_match(/: the parent clause names a column twice: x: in q\(x, x\)\z/, narrow.("in q(x, x)"))
    assert_match(/: the parent clause names no column of c: typo: in q\(x, typo\)\z/, narrow.("in q(x, typo)"))
    round = "relation a(n: symbol, up: symbol) lone per n, in b(up).\n" \
            "relation b(n: symbol, up: symbol) lone per n, in a(up).\n"
    assert_equal "(text):1:1: the parents of a lead back to it", program_error(round)
    wide = "relation p(a: symbol).\nrelation c(a: symbol, b: symbol) in p(a, b).\n"
    assert_match(/: the parent clause names more columns than p has: in p\(a, b\)\z/, program_error(wide))
    typed = "relation q(a: integer).\nrelation c(a: symbol) in q(a).\n"
    assert_match(/: column a of c is symbol, column a of q is integer: in q\(a\)\z/, program_error(typed))
    crossed = "relation q(a: integer, b: symbol).\nrelation c(x: integer, y: symbol, z: symbol) in q(z, x).\n"
    assert_match(/: column z of c is symbol, column a of q is integer: in q\(z, x\)\z/, program_error(crossed))
    assert_match(/such as a column typed by a relation or the relation's parent: some per b\z/,
                 parent_error("in p(a), some per b"))
  end

  def test_a_parent_without_a_key_over_the_matched_columns_names_the_clause_it_needs
    text = "relation field(record: symbol, column: symbol, w: integer).\n" \
           "relation field_type(record: symbol, field: symbol) in field(record, field).\n"
    assert_equal "(text):2:1: a parent needs a lone or one clause over its first 2 columns, so that a row nests " \
                 "under one of its rows: lone per (record, column): parent field: in field(record, field)",
                 program_error(text)
    one = "relation p(a: symbol, w: integer) lone.\nrelation c(x: symbol) in p(x).\n"
    assert_match(/: a parent needs a lone or one clause over its first column, .*: lone per a: parent p: in p\(x\)\z/,
                 program_error(one))
    later = "relation p(a: symbol, b: symbol, w: integer).\nrelation c(v: integer, x: symbol, y: symbol) in p(y, x).\n"
    assert_equal "(text):2:1: a parent needs a lone or one clause over its first 2 columns, so that a row nests " \
                 "under one of its rows: lone per (a, b): parent p: in p(y, x)", program_error(later)
  end

  def test_a_parent_with_a_some_clause_over_the_matched_columns_is_advised_one
    text = "relation d(n: symbol).\nrelation p(a: d, w: integer) some per a.\nrelation c(x: symbol) in p(x).\n"
    assert_match(/its rows: one per a in place of some per a: parent p: in p\(x\)\z/, program_error(text))
  end

  REASON = "a parent needs a lone or one clause over its first %s, so that a row nests under one of its rows: "

  def test_a_wide_parent_key_error_keeps_its_reason_within_the_limit
    columns = (1..64).map { format("col%03d", _1) }
    shared = columns.take(63)
    text = "relation p(#{columns.map { "#{_1}: symbol" }.join(', ')}).\n" \
           "relation c(#{shared.map { "#{_1}: symbol" }.join(', ')}) in p(#{shared.join(', ')}).\n"
    assert_operator program_error(text), :start_with?, "(text):2:1: #{format(REASON, '63 columns')}lone per (col001, "
  end

  def test_a_long_parent_name_keeps_the_reason_within_the_limit
    name = "p" * 250
    text = "relation #{name}(a: symbol, w: integer).\nrelation c(a: symbol) in #{name}(a).\n"
    assert_operator program_error(text), :start_with?, "(text):2:1: #{format(REASON, 'column')}lone per a: parent ppp"
  end

  def test_a_wide_parent_clause_error_gives_its_reason_before_the_clause
    columns = (1..64).map { format("col%03d", _1) }
    text = "relation c(#{columns.map { "#{_1}: symbol" }.join(', ')}) in q(#{columns.join(', ')}).\n"
    assert_match(/\A\(text\):1:1: the parent clause names no declared relation: q: in q\(col001, /,
                 program_error(text))
  end

  def test_a_dangling_finding_prints_its_columns_and_target
    text = "relation device(name: symbol).\nrelation reg(owner: device).\nreg(owner: :tv).\n"
    finding = Strata.program(text:).database.check.findings.first
    assert_equal "(text):3:1: reg(owner: :tv): no row of device begins with its owner", finding.to_s
  end

  def limited(text, **limits) = Strata.program(text:).database.check(limits: Strata::Limits.new(**limits))

  def test_the_step_limit_stops_a_cross_product_at_its_rule
    rows = (1..40).map { "e(a: #{_1})." }.join("\n")
    text = "relation e(a: integer).\nrelation p(a: integer, b: integer).\n#{rows}\n" \
           "p(a:, b:) if e(a:), e(a: b), a < 0.\n"
    assert_empty limited(text).findings
    error = assert_raises(Strata::LimitError) { limited(text, steps: 1000) }
    assert_equal "(text):43:1: a rule of p runs past the check's limit of 1000 steps", error.message
  end

  def test_the_step_limit_names_a_runaway_constraint
    rows = (1..40).map { "e(a: #{_1})." }.join("\n")
    text = "relation e(a: integer).\n#{rows}\nforbid pair if e(a: x), e(a: y), x > y + 100.\n"
    assert_empty limited(text).findings
    error = assert_raises(Strata::LimitError) { limited(text, steps: 1000) }
    assert_equal "(text):42:1: constraint pair runs past the check's limit of 1000 steps", error.message
  end

  def test_the_rows_limit_stops_a_runaway_rule_at_its_rule
    text = "relation n(a: integer).\nn(a: 0).\nn(a: b) if n(a:), b = a + 1.\n"
    error = assert_raises(Strata::LimitError) { limited(text, rows: 5000) }
    assert_equal "(text):3:1: a rule of n runs past the check's limit of 5000 derived rows", error.message
  end

  def test_stated_rows_and_findings_do_not_count_toward_the_rows_limit
    rows = (1..100).map { "e(a: #{_1})." }.join("\n")
    text = "relation e(a: integer).\n#{rows}\nforbid pair if e(a: x), e(a: y).\n"
    assert_equal 10_000, limited(text, rows: 1).findings.size
  end

  # The node {r, s} has four semi-naive variants, one for each atom over
  # the node, and no exit; the constraint has its own plan.
  def test_a_program_compiles_every_plan_when_it_is_built
    text = "relation r(a: integer).\nrelation s(a: integer).\nr(a: 0).\n" \
           "r(a:) if r(a:), s(a:).\ns(a:) if s(a:), r(a:).\nforbid big if r(a:), a > 1.\n"
    before = StrataPlanCounter.count
    program = Strata.program(text:)
    assert_equal 5, StrataPlanCounter.count - before
    node = program.nodes.find { _1.relations.include?(:r) }
    assert_equal [[], 4], [node.exits, node.variants.size]
    assert_equal [[:r], %i[s r], [:s], %i[r s]], node.variants.map { [_1.delta, *_1.olds] }
    assert_predicate program.checks.first.compiled.plan, :frozen?
  end

  def test_a_long_recursive_chain_runs_without_deep_ruby_recursion
    rows = (1..3000).map { "e(a: #{_1}, b: #{_1 + 1})." }.join("\n")
    program = Strata.program(text: "relation e(a: integer, b: integer).\nrelation r(a: integer).\n#{rows}\nr(a: 1).\nr(a: b) if r(a:), e(a:, b:).\n")
    assert_equal 3001, program.database.check!.rows(:r).count
  end

  def test_no_check_compiles_a_plan
    program = Strata.program(text: "relation e(a: integer).\nrelation r(a: integer).\nr(a:) if e(a:).\n" \
                                   "r(a: b) if r(a:), b = a + 1, b < 5.\nforbid big if r(a:), a > 9.\n")
    before = StrataPlanCounter.count
    database = program.database(text: "e(a: 1).\n")
    [database, database.with(program[:e].row.new(a: 2)), program.database(text: "e(a: 3).\n")].each(&:check)
    assert_equal 0, StrataPlanCounter.count - before
  end

  # The nodes are derived from the rules, so a program is never copied
  # with some of them changed.
  def test_a_program_is_not_copied_with_members_changed
    program = Strata.program(text: "relation e(a: integer).\nrelation r(a: integer).\ne(a: 1).\ne(a: 2).\n" \
                                   "r(a:) if e(a:), a = 1.\nr(a:) if e(a:), a = 2.\n")
    assert_equal [1, 2], program.database.check!.rows(:r).map(&:a)
    assert_raises(Strata::Error) { program.with(rules: [program.rules[1]].freeze) }
  end

  # A compiled chain is shared, so whatever it reads must be the check's
  # own: the tables, and the results its aggregate keeps (R43).
  def test_databases_sharing_compiled_rules_read_only_their_own_rows
    program = Strata.program(text: "relation e(a: integer, b: integer).\nrelation n(a: integer, c: integer).\n" \
                                   "relation k(a: integer).\nk(a: 1).\nn(a:, c:) if k(a:), c = count { e(a:, b:), b > 0 }.\n" \
                                   "forbid big if n(a:, c:), c > 1.\n")
    small = program.database(text: "e(a: 1, b: 1).\n")
    large = program.database(text: "e(a: 1, b: 1).\ne(a: 1, b: 2).\ne(a: 1, b: 3).\n")
    assert_equal [{ a: 1, c: 1 }], small.check!.rows(:n).map(&:to_h)
    assert_equal [[{ a: 1, c: 3 }]], large.check.findings.map { _1.rows.map(&:to_h) }
    assert_equal [{ a: 1, c: 1 }], program.database(text: "e(a: 1, b: 2).\n").check!.rows(:n).map(&:to_h)
  end

  def test_a_database_keeps_its_check_result
    clean = Strata.program(text: "relation e(a: integer).\ne(a: 1).\n").database
    assert_same clean.check, clean.check
    assert_same clean.check!, clean.check!
    assert_same clean.check(limits: Strata::Limits.new), clean.check
    rejected = Strata.program(text: "relation e(a: integer).\ne(a: 1).\ne(a: 1).\n").database
    first = assert_raises(Strata::Rejected) { rejected.check! }
    assert_same rejected.check.findings, first.findings
  end

  # Design section 8: a database keeps a result for each limits value, so
  # a check with tighter limits than a kept result still crosses them.
  def test_a_check_with_other_limits_evaluates_again
    rows = (1..40).map { "e(a: #{_1})." }.join("\n")
    database = Strata.program(text: "relation e(a: integer).\nrelation p(a: integer, b: integer).\n#{rows}\n" \
                                    "p(a:, b:) if e(a:), e(a: b).\n").database
    assert_empty database.check.findings
    assert_raises(Strata::LimitError) { database.check(limits: Strata::Limits.new(steps: 100)) }
    assert_raises(Strata::LimitError) { database.check!(limits: Strata::Limits.new(rows: 10)) }
    assert_same database.check!, database.check!
  end
end
