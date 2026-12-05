# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Editing a database (LANGUAGE.md R51, R52, R55 to R57; docs/design.md
# section 5.6) and building rows from Ruby (R56): the receiver is
# unchanged, an edit that changes nothing is refused, added rows are
# located at the call and ordered after every source. Expectations are
# written from the reference. The property of design section 9, edit
# equals rebuild, runs on random programs, sharing what an edit does not
# reach (design section 6.2), with its seeded failures: an edit that
# removes only a row's first statement, a graph hiding one dependency
# edge, a graph hiding the domains a node's columns are typed by, and a
# reused node whose statistics lose its steps. It runs again under small
# limits (R60), where a reused node that does not charge its recorded
# steps must be caught. The generator's seed is
# printed with every failure; STRATA_SEED repeats a run.

require "minitest/autorun"
require_relative "../lib/strata"
require_relative "program_generator"

# A test-only database whose without removes only the first statement of
# each row it is given.
class StrataFirstStatementDatabase < Strata::Database
  private

  def unstate(rows, gone)
    left = gone.dup
    rows.reject { left.delete([_1.relation, _1.values]) }
  end
end

# A test-only database whose edits all take the source position of the
# first edit, so rows of different edits order as rows.
class StrataSharedSourceDatabase < Strata::Database
  private

  def edit_source = sources.size
end

# A test-only database whose model takes the rows of derived relations
# from a check that does not see the rows edits added: a stale
# derivation that leaves every stated relation and every finding right.
class StrataStaleDerivedDatabase < Strata::Database
  private

  def evaluate(limits)
    report, tables = Strata::Evaluator.new(program, stated, limits:).call
    return Result.new(report:, model: nil, record: nil) unless report.findings.empty?

    _, stale = Strata::Evaluator.new(program, stated.reject { _1.at.source >= sources.size }, limits:).call
    rows = tables.to_h { |name, table| [name, (program.derived?(name) ? stale.fetch(name) : table).rows] }
    Result.new(report:, model: Strata::Model.new(program, rows.freeze, limits:), record: nil)
  end
end

# A test-only evaluator whose reused nodes and constraints charge none of
# the steps they recorded, though they keep and report them; and one
# whose reused nodes and constraints charge their steps but keep and
# report none.
class StrataUnchargedStepsEvaluator < Strata::Evaluator
  private

  def reuse(outcome, names) = super(outcome&.with(steps: 0), names) && outcome
end

class StrataUnreportedStepsEvaluator < Strata::Evaluator
  private

  def reuse(outcome, names) = super&.with(steps: 0)
end

# Test-only databases, each checking with its class's EVALUATOR.
class StrataEvaluatorDatabase < Strata::Database

  private

  def evaluate(limits)
    report, _, record = self.class::EVALUATOR.new(program, stated, limits:, earlier: @earlier[limits]).call
    Result.new(report:, model: (Strata::Model.new(program, record.rows, limits:) if report.findings.empty?), record:)
  end
end

class StrataUnchargedStepsDatabase < StrataEvaluatorDatabase
  EVALUATOR = StrataUnchargedStepsEvaluator
end

class StrataUnreportedStepsDatabase < StrataEvaluatorDatabase
  EVALUATOR = StrataUnreportedStepsEvaluator
end

# A test-only evaluator naming the nodes it evaluates, so a test can show
# which nodes a check reuses instead.
class StrataCountingEvaluator < Strata::Evaluator
  def evaluated = @evaluated ||= []

  private

  def evaluate(node)
    evaluated << node.relations
    super
  end

  def violations(check)
    evaluated << check.checked.statement.label
    super
  end
end

class StrataEditTest < Minitest::Test
  RULES = <<~DL
    relation r(x: 0..9).
    relation s(name: string).
    relation k(x: symbol).
    relation d(x: integer).
    k(x: :a).
    d(x:) if r(x:).
  DL

  def program = @program ||= Strata.program(text: RULES)
  def database(facts = "r(x: 1).\n") = program.database(text: facts)
  def r(x) = program[:r].row.new(x:)
  def misfits(db) = db.check.findings.map { _1.row.x }

  def test_with_returns_a_new_database_and_leaves_the_receiver_as_it_was
    db = database
    before = db.check
    edited = db.with(r(2))
    refute_same db, edited
    assert_equal [1], db.rows(:r).map(&:x)
    assert_equal [1, 2], edited.rows(:r).map(&:x)
    assert_equal before, db.check
    assert_equal [1, 2], edited.check!.rows(:d).map(&:x)
  end

  def test_without_and_replace_leave_the_receiver_as_it_was
    db = database("r(x: 1).\nr(x: 2).\n")
    assert_equal [2], db.without(r(1)).rows(:r).map(&:x)
    assert_equal [2, 3], db.replace(r(1), r(3)).rows(:r).map(&:x)
    assert_equal [1, 2], db.rows(:r).map(&:x)
  end

  def test_a_row_added_by_an_edit_is_located_at_the_call_column_zero
    line = __LINE__ + 1
    database.with(r(12)).check.findings => [finding]
    assert_equal [__FILE__, line, 0], [finding.location.file, finding.location.line, finding.location.column]
    assert finding.to_s.start_with?("#{__FILE__}:#{line}:0: ")
  end

  def test_a_replacing_row_is_located_at_the_replace_call
    line = __LINE__ + 1
    database.replace(r(1), r(12)).check.findings => [finding]
    assert_equal [__FILE__, line], [finding.location.file, finding.location.line]
  end

  # The rows of one edit share its location, so R52's later keys, kind
  # then row, order them.
  def test_rows_added_by_edits_order_after_every_source_edit_by_edit
    db = database("r(x: 15).\n").with(r(14)).with(r(13), r(11))
    assert_equal [15, 14, 11, 13], misfits(db)
  end

  def test_a_row_removed_and_added_again_orders_with_the_edits
    db = database("r(x: 11).\nr(x: 12).\n")
    assert_equal [12, 11], misfits(db.without(r(11)).with(r(11)))
  end

  def test_an_edit_of_an_edited_database_removes_a_row_it_added
    db = database.with(r(2))
    assert_equal [1], db.without(r(2)).rows(:r).map(&:x)
  end

  def test_without_removes_every_statement_of_a_row
    db = database("r(x: 1).\nr(x: 1).\nr(x: 2).\n")
    edited = db.without(r(1))
    assert_empty edited.check.findings
    assert_equal [2], edited.rows(:r).map(&:x)
  end

  def test_an_edit_that_changes_nothing_raises_row_error
    db = database
    refusals = {
      "with of a row already stated" => -> { db.with(r(1)) },
      "with of a row given twice" => -> { db.with(r(2), r(2)) },
      "without of a row not stated" => -> { db.without(r(2)) },
      "without of a row given twice" => -> { db.without(r(1), r(1)) },
      "replace of a row by itself" => -> { db.replace(r(1), r(1)) },
      "replace by a row already stated" => -> { database("r(x: 1).\nr(x: 2).\n").replace(r(1), r(2)) },
      "replace of a row not stated" => -> { db.replace(r(3), r(4)) },
      "with of no row" => -> { db.with },
      "without of no row" => -> { db.without }
    }
    refusals.each { |title, edit| assert_raises(Strata::RowError, title, &edit) }
  end

  def test_a_refused_edit_names_the_relation_and_the_row
    error = assert_raises(Strata::RowError) { database.with(r(1)) }
    assert_equal :r, error.relation
    assert_equal({ x: 1 }, error.pattern)
    assert_match(/r\(x: 1\)/, error.message)
  end

  def test_an_edit_of_a_relation_the_rules_state_or_derive_raises_row_error
    db = database
    assert_raises(Strata::RowError) { db.with(program[:k].row.new(x: :b)) }
    assert_raises(Strata::RowError) { db.without(program[:k].row.new(x: :a)) }
    error = assert_raises(Strata::RowError) { db.with(program[:d].row.new(x: 1)) }
    assert_equal :d, error.relation
  end

  def test_an_edit_takes_only_rows_of_its_programs_relations
    db = database
    other = Strata.program(text: "relation r(x: 0..9).\n")
    [42, { x: 2 }, nil, other[:r].row.new(x: 2)].each do |value|
      error = assert_raises(Strata::ValueError, value.inspect) { db.with(value) }
      assert value.equal?(error.value)
    end
  end

  def test_an_edit_checks_its_rows_values_before_anything_else
    db = database
    assert_raises(Strata::ValueError) { db.without(r(5), 42) }
    assert_raises(Strata::ValueError) { db.replace(r(1), :not_a_row) }
    assert_raises(Strata::ValueError) { db.with(program[:k].row.new(x: :b), 42) }
  end

  def test_an_edit_checks_every_value_again
    assert_raises(Strata::ValueError) { database.with(r(2).with(x: nil)) }
  end

  def test_a_row_is_checked_when_it_is_built
    row = program[:r].row
    [nil, 1.5, 2**64, "\xFF", "a".b].each do |value|
      assert_raises(Strata::ValueError, value.inspect) { row.new(x: value) }
    end
    assert_equal 12, row.new(12).x
    assert_equal :sym, row.new(x: :sym).x
  end

  def test_a_row_missing_a_column_or_naming_an_unknown_one_raises_value_error
    row = program[:r].row
    assert_raises(Strata::ValueError) { row.new }
    error = assert_raises(Strata::ValueError) { row.new(x: 1, y: 2) }
    assert_equal :y, error.value
  end

  def test_a_column_key_that_is_no_symbol_is_described_by_its_class_not_printed
    secret = Struct.new(:token).new("hunter2")
    error = assert_raises(Strata::ValueError) { program[:r].row.new(x: 1, **{ secret => 2 }) }
    refute_match(/hunter2/, error.message)
    assert_same secret, error.value
  end

  def test_a_row_keeps_a_frozen_copy_of_a_string
    given = +"abc"
    row = program[:s].row.new(name: given)
    given << "d"
    assert_equal "abc", row.name
    assert_predicate row.name, :frozen?
    assert_instance_of String, row.name
  end

  # A String subclass whose methods claim a binary string is UTF-8 decides
  # nothing: the plain copy is judged.
  class ClaimsUtf8 < String
    def encoding = Encoding::UTF_8
    def valid_encoding? = true
  end

  def test_a_row_built_by_with_is_checked_and_keeps_a_copy
    row = program[:s].row.new(name: "a")
    assert_raises(Strata::ValueError) { row.with(name: nil) }
    given = +"ab"
    copy = row.with(name: given)
    given << "c"
    assert_equal "ab", copy.name
    assert_predicate copy.name, :frozen?
    assert_same row, row.with
  end

  def test_a_string_subclass_is_judged_by_its_plain_copy
    assert_raises(Strata::ValueError) { program[:s].row.new(name: ClaimsUtf8.new("\xFF".b)) }
    name = program[:s].row.new(name: ClaimsUtf8.new("ok")).name
    assert_instance_of String, name
  end

  # Edit equals rebuild (design section 9): each database checked along a
  # line of edits checks to the same findings, skipped names, model and
  # statistics, but for what it marks reused (design section 5.5), or
  # crosses a limit with the same message and location, as one built from
  # sources stating the same rows: the facts source with every removed
  # row's lines blanked, then one source for each added row in the order
  # added. The locations of added rows differ by R51, so findings compare
  # with every location after the facts source written as :edited. Column
  # b of e1 is 0..4 and edits add rows with b up to 6, so some added rows
  # misfit and their findings' order is compared.
  SEED = Integer(ENV.fetch("STRATA_SEED", Random.new_seed % (2**32)))
  SCENARIOS = 40
  BASES = StrataProgramGenerator::BASES
  FIXED_RULES = "relation e0(a: integer, b: integer).\nrelation e1(a: integer, b: 0..4).\n"

  # Fixed scenarios each seeded failure shows in: a row stated twice and
  # removed; two misfitting rows added whose order as rows is the reverse
  # of the order of their edits; a row added that a rule derives from;
  # one that a rule derives from through another, with a constraint it
  # violates; a row removed from the domain of a base relation; and a row
  # added to e0 while a node reading only e1 counts steps that are
  # reused.
  FIXED = [{ rules: FIXED_RULES, facts: ["e0(a: 1, b: 1).", "e0(a: 1, b: 1).", "e0(a: 2, b: 2)."],
             edits: [[:without, [:e0, 1, 1]]] },
           { rules: FIXED_RULES, facts: ["e1(a: 0, b: 0)."],
             edits: [[:with, [:e1, 2, 5]], [:with, [:e1, 1, 6]]] },
           { rules: "#{FIXED_RULES}relation d(a: integer, b: integer).\nd(a:, b:) if e0(a:, b:).\n",
             facts: ["e0(a: 1, b: 1)."], edits: [[:with, [:e0, 2, 2]]] },
           { rules: "#{FIXED_RULES}relation d(a: integer, b: integer).\nrelation d2(a: integer, b: integer).\n" \
                    "d(a:, b:) if e0(a:, b:).\nd2(a:, b:) if d(a:, b:).\nforbid big if d2(a:, b:), b > 1.\n",
             facts: ["e0(a: 1, b: 1)."], edits: [[:with, [:e0, 2, 2]]] },
           { rules: "relation e0(a: integer, b: integer).\nrelation e1(a: e0, b: 0..4).\n",
             facts: ["e0(a: 1, b: 1).", "e1(a: 1, b: 1)."], edits: [[:without, [:e0, 1, 1]]] },
           { rules: "#{FIXED_RULES}relation d(a: integer, b: integer).\nrelation f(a: integer, b: integer).\n" \
                    "d(a:, b:) if e1(a:), e1(a: b).\nf(a:, b:) if e0(a:, b:).\n",
             facts: ["e1(a: 0, b: 0).", "e1(a: 1, b: 1).", "e0(a: 1, b: 1)."], edits: [[:with, [:e0, 2, 2]]] }].freeze

  def scenario(seed)
    random = Random.new(seed)
    facts, rules = StrataProgramGenerator.new(seed).call.partition { _1.text.match?(/\Ae\d\(/) }
    stated = facts.map do |fact|
      relation, a, b = fact.text.match(/\A(e\d)\(a: (\d+), b: (\d+)\)/).captures
      [relation.to_sym, Integer(a), Integer(b)]
    end
    { rules: rules.join("\n").sub(/(relation e1\(a: \w+, b: )integer/) { "#{$1}0..4" },
      facts: facts.map(&:text), edits: edits(random, stated.uniq) }
  end

  # Edits that each change something: a list of [:with, row],
  # [:without, row] and [:replace, old, new], a row being [relation, a, b].
  # Three scenarios in four edit one base relation only, so the nodes on
  # the other's side are reused.
  def edits(random, stated)
    left = stated
    bases = random.rand(4).zero? ? BASES : [BASES.sample(random:)]
    Array.new(1 + random.rand(4)).filter_map do
      fresh = Array.new(20) { [bases.sample(random:), random.rand(7), random.rand(7)] }.find { !left.include?(_1) }
      old = left.select { bases.include?(_1.first) }.sample(random:)
      edit = case random.rand(3)
             in 0 if fresh then [:with, fresh]
             in 1 if old then [:without, old]
             in 2 if old && fresh then [:replace, old, fresh]
             else nil
             end
      edit&.tap { left = stated_after(left, _1) }
    end
  end

  def stated_after(stated, (operation, *rows))
    case operation
    in :with then [*stated, *rows]
    in :without then stated - rows
    in :replace then [*(stated - [rows.first]), rows.last]
    end
  end

  def scenarios = [*Array.new(SCENARIOS) { scenario(SEED + _1) }, *FIXED]

  # The outcomes of checks, under limits, along the line of databases
  # the edits make: the base and every second database after it are
  # checked before they are edited, and the last one is checked, so each
  # checked database after the base reuses the result of its parent or
  # of an earlier one (design section 6.2), unless that check crossed the
  # limits.
  def edited(scenario, program, kind:, limits:, edited_from:)
    row = ->((relation, a, b)) { program[relation].row.new(a:, b:) }
    base = kind.build(program, text: scenario[:facts].join("\n"))
    schedule = checked_after(scenario[:edits])
    last, checks = scenario[:edits].each_with_index.reduce([base, []]) do |(db, done), ((operation, *rows), index)|
      checked = schedule.include?(index) ? [*done, outcome(db, limits:, edited_from:)] : done
      [db.public_send(operation, *rows.map(&row)), checked]
    end
    [*checks, outcome(last, limits:, edited_from:)]
  end

  # The numbers of edits after which a database of the line is checked:
  # every even number below the count of edits, and the count.
  def checked_after(edits) = [*edits.each_index.select(&:even?), edits.size]

  # The outcomes of the same checks of databases rebuilt from sources:
  # each states the rows left after as many edits as its counterpart.
  def rebuilt_checks(scenario, program, limits:, edited_from:)
    checked_after(scenario[:edits]).map do |count|
      outcome(rebuilt(scenario.merge(edits: scenario[:edits].take(count)), program), limits:, edited_from:)
    end
  end

  # The database stating, from sources, the rows the edits leave.
  def rebuilt(scenario, program)
    text = ->((relation, a, b)) { "#{relation}(a: #{a}, b: #{b})." }
    lines, added = scenario[:edits].reduce([scenario[:facts], []]) do |(facts, adds), (operation, *rows)|
      gone = operation == :with ? [] : [text.(rows.first)]
      [facts.map { gone.include?(_1) ? "" : _1 }, [*(adds - gone), *(text.(rows.last) unless operation == :without)]]
    end
    program.database(text: [lines.join("\n"), *added])
  end

  # The findings, skipped names, model and statistics of a check, or the
  # message and location of the LimitError it raises. A limit is crossed at a rule or
  # a constraint, never at an added row, so its location is compared as
  # it is.
  def outcome(db, limits:, edited_from:)
    report = db.check(limits:)
    findings = report.findings.map do |finding|
      finding.with(location: finding.location.source >= edited_from ? :edited : finding.location)
    end
    model = report.findings.empty? ? db.check!(limits:).then { |m| db.program.relations.each_key.map { m.rows(_1).to_a } } : nil
    [findings, report.skipped, model, unmarked(report.stats)]
  rescue Strata::LimitError => e
    [e.message, e.location]
  end

  # Statistics with each reused node and constraint marked evaluated, as
  # a fresh check marks it.
  def unmarked(stats) = stats.with(nodes: stats.nodes.map { evaluated(_1) }, constraints: stats.constraints.map { evaluated(_1) })
  def evaluated(unit) = unit.status == :reused ? unit.with(status: :evaluated) : unit

  # The rows, and the steps, each node and constraint a check of db does
  # not skip counts, in the order the check evaluates them.
  def counts(db)
    _, _, record = Strata::Evaluator.new(db.program, db.stated, limits: Strata::Limits.new).call
    units = [*record.nodes, *record.checks].compact
    [units.map(&:rows), units.map(&:steps)]
  end

  # Small limits for a scenario, drawn from what checks of the final
  # database and of the earlier one it may reuse count: the last one
  # checked before it (checked_after). A limit on rows alone, and one on
  # steps alone, is put at each edge: the earlier count, which the
  # earlier check just fits; one below the final count, which the final
  # check just crosses; and one below what the final check has counted
  # at the end of a node or constraint drawn among those that count
  # something, so the final check crosses inside it, whether or not the
  # edited database reuses it. A limit on both is drawn between the two
  # counts, and another from one to a quarter past the larger.
  def small_limits(scenario, program, random:)
    earlier = scenario.merge(edits: scenario[:edits].take(checked_after(scenario[:edits])[-2]))
    rows, steps = counts(rebuilt(earlier, program)).zip(counts(rebuilt(scenario, program))).map do |before, units|
      { edges: [before.sum, units.sum - 1, inside(units, random)].map { _1.clamp(1, nil) },
        between: between(before.sum, units.sum, random:), anywhere: up_to([before.sum, units.sum].max, random) }
    end
    [*rows[:edges].map { Strata::Limits.new(rows: _1) }, *steps[:edges].map { Strata::Limits.new(steps: _1) },
     Strata::Limits.new(rows: rows[:between], steps: steps[:between]),
     Strata::Limits.new(rows: rows[:anywhere], steps: steps[:anywhere])]
  end

  # One below the running total at the end of a unit, drawn among the
  # units that count something; zero when none does.
  def inside(units, random)
    ends = units.each_with_index.filter_map { |count, index| units.take(index + 1).sum if count.positive? }
    ends.empty? ? 0 : ends.sample(random:) - 1
  end

  def between(earlier, final, random:) = random.rand(Range.new(*[earlier, final].minmax)).clamp(1, nil)
  def up_to(count, random) = 1 + random.rand(count + (count / 4) + 1)

  # The random draws of a scenario's limits: a seed apart from the one
  # its program and edits are drawn from.
  def limits_random(index) = Random.new(SEED + index + (2**32))

  # The indexes of the scenarios whose database built by edits, of the
  # class given, checks otherwise than its rebuilt one, or whose edits
  # raise: every edit of a scenario changes something. With small, it
  # checks each scenario under the small limits drawn for it, each along
  # its own line of edits.
  def disagreeing(kind, graph: :itself.to_proc, small: false)
    scenarios.each_with_index.filter_map do |kase, index|
      program = graph.(Strata.program(text: kase[:rules]))
      edited_from = program.sources.size + 1
      draws = small ? small_limits(kase, program, random: limits_random(index)) : [Strata::Limits.new]
      index unless draws.all? do |limits|
        edited(kase, program, kind:, limits:, edited_from:) == rebuilt_checks(kase, program, limits:, edited_from:)
      end
    rescue Strata::RowError
      index
    end
  end

  def test_a_database_built_by_edits_checks_as_one_built_from_sources
    assert_empty disagreeing(Strata::Database), "seed #{SEED}"
  end

  def test_an_edit_removing_only_a_rows_first_statement_is_caught
    refute_empty disagreeing(StrataFirstStatementDatabase), "seed #{SEED}"
  end

  def test_a_stale_derivation_after_an_edit_is_caught
    refute_empty disagreeing(StrataStaleDerivedDatabase), "seed #{SEED}"
  end

  def test_edits_sharing_one_source_position_are_caught
    refute_empty disagreeing(StrataSharedSourceDatabase), "seed #{SEED}"
  end

  # A test-only program whose graph hides one dependency edge: the last
  # node reading another node loses its first read, so a check may reuse
  # it after an edit reaches it.
  def hiding_an_edge(program)
    last = program.nodes.rindex { _1.reads.any? }
    return program unless last

    nodes = program.nodes.dup
    nodes[last] = nodes[last].with(reads: nodes[last].reads.drop(1).freeze)
    Strata::Program.new(**program.to_h, nodes: nodes.freeze)
  end

  def test_a_graph_hiding_a_dependency_edge_is_caught
    refute_empty disagreeing(Strata::Database, graph: method(:hiding_an_edge)), "seed #{SEED}"
  end

  # A test-only program whose nodes do not read the domains typing their
  # columns (R44) unless their rules read them too, so a check may reuse a
  # node after an edit changes a domain it checks its rows against.
  def hiding_domains(program)
    nodes = program.nodes.map do |node|
      bodies = node.rules.flat_map { Strata::Syntax.relations(program.rules.fetch(_1).statement.body) }
      node.with(reads: (node.reads & bodies).freeze)
    end
    Strata::Program.new(**program.to_h, nodes: nodes.freeze)
  end

  def test_a_graph_hiding_the_domains_a_node_reads_is_caught
    refute_empty disagreeing(Strata::Database, graph: method(:hiding_domains)), "seed #{SEED}"
  end

  def test_a_database_built_by_edits_crosses_small_limits_as_one_built_from_sources
    assert_empty disagreeing(Strata::Database, small: true), "seed #{SEED}"
  end

  def test_a_reused_node_whose_statistics_lose_its_steps_is_caught
    refute_empty disagreeing(StrataUnreportedStepsDatabase), "seed #{SEED}"
  end

  def test_a_reused_node_that_does_not_charge_its_steps_is_caught
    refute_empty disagreeing(StrataUnchargedStepsDatabase, small: true), "seed #{SEED}"
  end

  # The rebuilt databases of many generated scenarios, without the fixed
  # ones, give every kind of finding, skip nodes, and under small limits
  # both cross a limit and fit.
  def test_generated_scenarios_reach_every_finding_kind_and_both_sides_of_small_limits
    kinds, skips, crossed = Array.new(150) { scenario(SEED + _1) }.each_with_index.map do |kase, index|
      program = Strata.program(text: kase[:rules])
      fresh = rebuilt(kase, program)
      report = fresh.check
      crossings = small_limits(kase, program, random: limits_random(index)).map { crosses?(fresh, _1) }
      [report.findings.map(&:class), report.skipped.any?, crossings]
    end.transpose
    assert_equal %w[Dangling Duplicate Failure Misfit Missing Restated Violation],
                 kinds.flatten.uniq.map { _1.name.split("::").last }.sort, "seed #{SEED}"
    assert_includes skips, true, "seed #{SEED}"
    assert_includes crossed.flatten, true, "seed #{SEED}"
    assert_includes crossed.flatten, false, "seed #{SEED}"
  end

  def crosses?(db, limits)
    db.check(limits:)
    false
  rescue Strata::LimitError
    true
  end

  SHARED = <<~DL
    relation x(a: integer).
    relation q(a: integer, b: integer).
    relation r(a: integer, b: integer).
    relation e(a: integer).
    relation p(a: integer, b: integer).
    p(a:, b:) if e(a:), e(a: b).
    q(a:, b:) if x(a:), x(a: b).
    r(a:, b:) if q(a:, b:).
    forbid wide if r(a:, b:), b > 1.
  DL

  def shared = @shared ||= Strata.program(text: SHARED)

  # Of the nodes x, q, r, e and p and the constraint wide, an edit of x
  # reaches x, q through x, r through q, and wide through r; e and p are
  # reused.
  def test_a_node_an_edit_does_not_reach_is_not_evaluated_again
    base = shared.database(text: "e(a: 1).\ne(a: 2).\nx(a: 1).\n")
    edited = base.with(shared[:x].row.new(a: 2))
    _, _, record = Strata::Evaluator.new(shared, base.stated, limits: Strata::Limits.new).call
    earlier = Strata::Evaluator::Earlier.new(record:, changed: { x: true }.freeze)
    counting = StrataCountingEvaluator.new(shared, edited.stated, limits: Strata::Limits.new, earlier:)
    report, tables, = counting.call
    fresh, = Strata::Evaluator.new(shared, edited.stated, limits: Strata::Limits.new).call
    assert_equal [[:x], [:q], [:r], :wide], counting.evaluated
    assert_equal %i[evaluated evaluated evaluated reused reused], report.stats.nodes.map(&:status)
    assert_equal fresh, report.with(stats: unmarked(report.stats))
    assert_equal [{ a: 1, b: 2 }, { a: 2, b: 2 }], report.findings.map { _1.bindings }
    assert_equal [[1, 1], [1, 2], [2, 1], [2, 2]], tables.fetch(:r).rows.sort
    assert_equal [[1, 1], [1, 2], [2, 1], [2, 2]], tables.fetch(:p).rows.sort
  end

  # x, q and r are evaluated before e and p. The base fits the limit;
  # after the edit q and r count more, the counts p's earlier evaluation
  # recorded no longer fit, and p crosses the limit as it does in a fresh
  # database.
  def assert_limit_crossed_as_fresh(limits)
    facts = (1..10).map { "e(a: #{_1}).\n" }.join
    base = shared.database(text: "#{facts}x(a: 1).\n")
    base.check(limits:)
    fresh = assert_raises(Strata::LimitError) { shared.database(text: "#{facts}x(a: 1).\nx(a: 2).\n").check(limits:) }
    reusing = assert_raises(Strata::LimitError) { base.with(shared[:x].row.new(a: 2)).check(limits:) }
    assert_match(/a rule of p/, fresh.message)
    assert_equal [fresh.message, fresh.location], [reusing.message, reusing.location]
  end

  def test_steps_cross_the_limit_as_in_a_fresh_database_when_reused_counts_do_not_fit
    assert_limit_crossed_as_fresh(Strata::Limits.new(steps: 115))
  end

  def test_rows_cross_the_limit_as_in_a_fresh_database_when_reused_counts_do_not_fit
    assert_limit_crossed_as_fresh(Strata::Limits.new(rows: 103))
  end

  # It keeps no database and does not show the rows of its earlier
  # check, which may hold a row an edit removed.
  def test_an_edited_database_keeps_no_database
    base = shared.database(text: "e(a: 1).\nx(a: 4242).\n")
    base.check
    edited = base.without(shared[:x].row.new(a: 4242)).with(shared[:x].row.new(a: 1)).with(shared[:x].row.new(a: 2))
    refute edited.instance_variables.any? { edited.instance_variable_get(_1).is_a?(Strata::Database) }
    refute_includes edited.inspect, "4242"
    assert_equal [[1, 2], [2, 2]], edited.check.findings.map { _1.bindings.values }
  end
end
