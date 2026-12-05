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

# Random programs over two base relations e0 and e1 and four derived ones:
# p0 and p1 may read each other (one node), p2 and p3 may read each other
# and p0 and p1, and negation and aggregates read only a lower node, so
# every program is stratified. Every variable occurs at least twice.
class StrataProgramGenerator
  Statement = Data.define(:text, :body) do
    def to_s(literals = body) = literals ? "#{text} if #{literals.join(', ')}." : text
  end

  BASES = %i[e0 e1].freeze
  LOWER = %i[p0 p1].freeze
  UPPER = %i[p2 p3].freeze

  def initialize(seed)
    @random = Random.new(seed)
  end

  # The program's statements, its rules with their body literals as a
  # list, so a test can shuffle both.
  def call = [*declarations, *facts, *[*LOWER, *UPPER].flat_map { rules(_1) }, *constraints]

  private

  def pick(list) = list[@random.rand(list.size)]
  def chance(p) = @random.rand < p

  def declarations =
    [*BASES, *LOWER, *UPPER].map do |name|
      clause = name != :e0 && chance(0.15) ? " lone per a" : ""
      Statement.new(text: "relation #{name}(a: integer, b: integer)#{clause}.", body: nil)
    end

  def facts =
    BASES.flat_map do |name|
      Array.new(3 + @random.rand(8)) { Statement.new(text: "#{name}(a: #{@random.rand(5)}, b: #{@random.rand(5)}).", body: nil) }
    end

  def rules(head)
    readable = LOWER.include?(head) ? [*BASES, *LOWER] : [*BASES, *LOWER, *UPPER]
    lower = LOWER.include?(head) ? BASES : [*BASES, *LOWER]
    Array.new(1 + @random.rand(2)) { rule(head, readable, lower) }
  end

  def rule(head, readable, lower)
    return aggregate(head, lower) if UPPER.include?(head) && chance(0.2)

    length = 1 + @random.rand(3)
    names = [:x, *Array.new(length - 1) { :"v#{_1}" }, :y]
    atoms = names.each_cons(2).map { |a, b| "#{pick(readable)}(a: #{a}, b: #{b})" }
    extras = [*("not #{pick(lower)}(a: x, b: y)" if chance(0.3)),
              *("#{pick(%w[x y])} #{pick(%w[< <= != >=])} #{@random.rand(5)}" if chance(0.3)),
              *("x != y" if chance(0.2))]
    Statement.new(text: "#{head}(a: x, b: y)", body: atoms + extras)
  end

  def aggregate(head, lower) =
    Statement.new(text: "#{head}(a: x, b: n)",
                  body: ["#{pick(BASES)}(a: x)", "n = #{pick(%w[count sum(w) max(w)])} { #{pick(lower)}(a: x, b: w), w >= 0 }"])

  def constraints =
    Array.new(@random.rand(3)) do |index|
      Statement.new(text: "forbid c#{index}", body: ["#{pick([*LOWER, *UPPER])}(a: x, b: y)", "x = #{@random.rand(5)}", "y > x"])
    end
end

# A test-only evaluator that reruns every rule of a node against all its
# rows until nothing changes: the naive fixed point.
class StrataNaiveEvaluator < Strata::Evaluator
  private

  def fixpoint(rules, own)
    chains = rules.map { |checked, index| rule_chain(checked, index) }
    tables = own.keys.map { @tables.fetch(_1) }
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

  def variants(...) = super.then { _1.size > 1 ? _1[0..-2] : _1 }
end

# An evaluator counting the rule chains it compiles, and among them the
# semi-naive variants.
class StrataCompileCountingEvaluator < Strata::Evaluator
  def chains_compiled = @chains_compiled || 0
  def variants_compiled = @variants_compiled || 0

  private

  def compile_rule(checked, views:)
    @chains_compiled = chains_compiled + 1
    @variants_compiled = variants_compiled + 1 unless views.empty?
    super
  end
end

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

  def test_the_generator_makes_recursive_negating_and_folding_programs
    text = seeds.flat_map { statements(_1) }.join("\n")
    assert_match(/^p0\(a: x, b: y\) if .*p0\(/, text)
    assert_match(/not /, text)
    assert_match(/ = (count|sum|max)/, text)
  end

  def test_a_row_class_answers_relation_with_its_declaration
    program = Strata.program(text: "relation a(x: integer).\n")
    assert_equal [:x], program[:a].row.relation.column_names
    assert_equal 1, program[:a].row.new(x: 1).x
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

  # Of the four semi-naive variants of the node {r, s}, only the one
  # reading the delta of r has work: s never holds a row.
  def test_a_variant_is_compiled_only_when_it_has_work
    text = "relation r(a: integer).\nrelation s(a: integer).\nr(a: 0).\n" \
           "r(a:) if r(a:), s(a:).\ns(a:) if s(a:), r(a:).\n"
    database = Strata.program(text:).database
    evaluator = StrataCompileCountingEvaluator.new(database.program, database.stated, limits: Strata::Limits.new)
    evaluator.call
    assert_equal 1, evaluator.variants_compiled
  end

  def test_a_long_recursive_chain_runs_without_deep_ruby_recursion
    rows = (1..3000).map { "e(a: #{_1}, b: #{_1 + 1})." }.join("\n")
    program = Strata.program(text: "relation e(a: integer, b: integer).\nrelation r(a: integer).\n#{rows}\nr(a: 1).\nr(a: b) if r(a:), e(a:, b:).\n")
    assert_equal 3001, program.database.check!.rows(:r).count
  end

  def counted_check(database)
    evaluator = StrataCompileCountingEvaluator.new(database.program, database.stated, limits: Strata::Limits.new)
    evaluator.call
    evaluator.chains_compiled
  end

  def test_the_databases_of_one_program_share_its_compiled_rules
    program = Strata.program(text: "relation e(a: integer).\nrelation r(a: integer).\nr(a:) if e(a:).\n" \
                                   "r(a: b) if r(a:), b = a + 1, b < 5.\n")
    assert_equal 2, counted_check(program.database(text: "e(a: 1).\n"))
    assert_equal 0, counted_check(program.database(text: "e(a: 2).\n"))
  end

  # Its plans are keyed by the program's own statements, so a program is
  # never copied with some of them changed.
  def test_a_program_is_not_copied_with_its_plans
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
