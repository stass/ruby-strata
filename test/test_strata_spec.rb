# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# The Strata spec suite (LANGUAGE.md, "Testing"). The
# cases in test/spec/ are written by hand from the reference;
# this file checks that every rule of the reference has a case, that every
# case names a rule, and that every case has the shape case.rb describes,
# and runs the cases against the engine: a case expecting an error at the
# program stage raises it, and every other case's rules build a program.

require "minitest/autorun"
require_relative "../lib/strata"

CASE_FILES = Dir[File.join(__dir__, "spec", "cases_*.rb")].sort.freeze unless defined?(CASE_FILES)
CASE_FILES.each { require _1 }

# Shape checks of one case: each function returns a list of problems,
# empty when the part is well formed.
module StrataSpecShape
  module_function

  def problem(ok, message) = ok ? [] : [message]

  def rules?(value) = value.is_a?(String) || (value.is_a?(Array) && !value.empty? && value.all?(String))

  def symbol_keys?(value) = value.is_a?(Hash) && value.keys.all?(Symbol)

  def location?(value)
    case value
    in [Integer => line, Integer => column] then line.positive? && column.positive?
    else false
    end
  end

  def problems(kase) =
    [*header(kase), *edits(kase.edits), *query(kase.query), *limits(kase.limits),
     *expect(kase)]

  def header(kase) = [
    *problem(kase.rule.is_a?(Symbol) && kase.rule.match?(/\AR\d+\z/), "rule is not a Symbol R<n>"),
    *problem(kase.title.is_a?(String) && !kase.title.empty?, "title is empty"),
    *problem(rules?(kase.rules), "rules is not a String or a list of Strings"),
    *problem(kase.facts.is_a?(Array) && kase.facts.all?(String), "facts is not a list of Strings"),
    *problem(!(kase.expect in { stage: :program }) || kase.facts == [], "facts of a program-stage case are never read")
  ]

  def edits(list) = list.is_a?(Array) ? list.flat_map { edit(_1) } : ["edits is not an Array"]

  def edit(step)
    case step
    in [:with, *rows, Hash => keywords] then rows.flat_map { row(_1) } + text_keywords(keywords)
    in [:with | :without, *rows] unless rows.empty? then rows.flat_map { row(_1) }
    in [:replace, old, new] then row(old) + row(new)
    else ["bad edit #{step.inspect[0, 60]}"]
    end
  end

  # The keywords of an edit from text: text: and name:, each a String or
  # a list of Strings, at least one of them given.
  def text_keywords(keywords) = [
    *problem(!keywords.empty? && (keywords.keys - %i[text name]).empty?, "edit keywords are not text: and name:"),
    *problem(keywords.values.all? { _1.is_a?(String) || (_1.is_a?(Array) && _1.all?(String)) },
             "edit text: or name: is not a String or a list of Strings")
  ]

  def row(value)
    case value
    in [Symbol, Hash => columns] then problem(symbol_keys?(columns), "row keys are not Symbols")
    else ["bad row #{value.inspect[0, 60]}"]
    end
  end

  def query(value)
    case value
    in nil then []
    in { text: String, bindings: } if value.size == 2
      problem(symbol_keys?(bindings), "bad bindings")
    else ["bad query #{value.inspect[0, 60]}"]
    end
  end

  def limits(value)
    problem(value.is_a?(Hash) && (value.keys - %i[rows steps]).empty? &&
              value.values.all? { _1.is_a?(Integer) && _1.positive? },
            "bad limits #{value.inspect}")
  end

  def expect(kase)
    return ["expect is not a Hash"] unless kase.expect.is_a?(Hash)

    outcome = StrataSpec::OUTCOMES & kase.expect.keys
    return ["expect names #{outcome.size} outcomes, not one"] unless outcome.size == 1

    outcome = outcome.first
    extra = kase.expect.keys - [outcome] - StrataSpec::EXTRAS.fetch(outcome)
    return ["expect has unknown keys #{extra}"] unless extra.empty?

    query_used = outcome == :answers || kase.expect[:stage] == :query
    [*problem(kase.query.nil? || query_used, "a query is given but not asserted"),
     *outcome_problems(outcome, kase)]
  end

  def outcome_problems(outcome, kase)
    expect = kase.expect
    case outcome
    in :rows then rows_problems(expect[:rows])
    in :findings then findings_problems(expect)
    in :error then error_problems(expect, kase)
    in :answers
      answers = expect[:answers]
      problem(kase.query && answers.is_a?(Array) && answers.all? { symbol_keys?(_1) },
              "answers need a query and a list of Hashes")
    in :dump
      case expect[:dump]
      in { relation: Symbol, text: String } then []
      else ["bad dump"]
      end
    end
  end

  def rows_problems(rows)
    ok = rows.is_a?(Hash) && rows.all? do |relation, list|
      relation.is_a?(Symbol) && list.is_a?(Array) && list.all? { symbol_keys?(_1) }
    end
    problem(ok, "bad rows")
  end

  def findings_problems(expect)
    findings = expect[:findings]
    skipped = expect.fetch(:skipped, [])
    [*(findings.is_a?(Array) ? findings.flat_map { finding(_1) } : ["findings is not an Array"]),
     *problem(skipped.is_a?(Array) && skipped.all?(Symbol), "skipped is not a list of Symbols"),
     *problem(expect.fetch(:printable, true) == true, "printable is not true")]
  end

  def finding(value)
    return ["finding is not a Hash"] unless value.is_a?(Hash) && !value.empty?

    kind = value.keys.first
    members = StrataSpec::KINDS[kind]
    return ["unknown finding kind #{kind.inspect}"] unless members

    extra = value.keys - [kind, *members, :at, :source]
    missing = members - value.keys
    [*problem(extra.empty?, "#{kind} has unknown members #{extra}"),
     *problem(missing.empty?, "#{kind} lacks #{missing}"),
     *problem(!value.key?(:at) || location?(value[:at]), "#{kind} has a bad location"),
     *problem(!value.key?(:source) || (value[:source].is_a?(Integer) && !value[:source].negative?),
              "#{kind} has a bad source"),
     *problem(!value.key?(:source) || value.keys.last == :source, "#{kind} has source: before another member"),
     *finding_members(value)]
  end

  def finding_members(value)
    case value
    in { violation: Symbol, bindings: Hash => bindings, rows: Array => rows }
      problem(symbol_keys?(bindings), "binding names are not Symbols") + rows.flat_map { row(_1) }
    in { misfit: subject, column: Symbol } then row(subject)
    in { dangling: subject, columns: [Symbol, *] => columns, target: Symbol }
      problem(columns.all?(Symbol), "dangling columns are not Symbols") + row(subject)
    in { duplicate: Symbol, key: Hash => key, rows: Array => rows }
      problem(symbol_keys?(key), "key columns are not Symbols") + rows.flat_map { row(_1) }
    in { missing: Symbol, key: Hash => key }
      problem(symbol_keys?(key), "key columns are not Symbols")
    in { restated: subject, first: } if location?(first) then row(subject)
    in { failure: Symbol, operands: Array } then []
    else ["bad members in #{value.inspect[0, 80]}"]
    end
  end

  def error_problems(expect, kase)
    error = expect[:error]
    stage = expect[:stage]
    [*problem(StrataSpec::ERRORS.include?(error), "unknown error #{error.inspect}"),
     *problem(StrataSpec::STAGES.include?(stage), "unknown or missing stage #{stage.inspect}"),
     *problem(stage != :query || kase.query, "stage query without a query"),
     *problem(stage != :edit || !kase.edits.empty?, "stage edit without edits"),
     *problem(error != :Rejected || stage == :check, "Rejected comes only from check!"),
     *problem(!expect.key?(:at) || location?(expect[:at]), "bad error location")]
  end

  # The rules of the reference that no case tests.
  def uncovered(rules, cases) = rules - cases.map(&:rule)
end

# Runs one case against the engine: each function returns nil when the
# engine meets the expectation, otherwise what went wrong.
module StrataSpecRun
  module_function

  def program_problem(kase)
    expected = Strata.const_get(kase.expect[:error])
    Strata.program(text: kase.rules)
    "built a program, expected #{expected}"
  rescue Strata::Error => e
    error_problem(e, expected, kase.expect[:at])
  end

  # Runs a case past the program stage: builds the database, applies its
  # edits, checks it, runs its query on the model and compares the
  # outcome. A row of an edit is built at the edit stage, so a value R56
  # refuses raises there.
  def problem(kase)
    expect = kase.expect
    expected = expect[:error] && Strata.const_get(expect[:error])
    stage = :database
    program = Strata.program(text: kase.rules)
    database = Strata.database(program, text: kase.facts)
    stage = :edit
    database = kase.edits.reduce(database) { |db, step| apply(program, db, step) }
    stage = :check
    limits = Strata::Limits.new(**kase.limits)
    return rows_problem(database.check!(limits:), expect[:rows]) if expect.key?(:rows)
    return findings_problem(database.check(limits:), expect) if expect.key?(:findings)
    return dump_problem(database.check!(limits:), expect[:dump]) if expect.key?(:dump)

    model = database.check!(limits:)
    return "checked without error, expected #{expected} at #{expect[:stage]}" unless kase.query

    stage = :query
    answers = model.query(kase.query[:text], **kase.query[:bindings]).map(&:to_h)
    return answers_problem(answers, expect[:answers]) if expect.key?(:answers)

    "answered without error, expected #{expected} at #{expect[:stage]}"
  rescue Strata::Rejected => e
    return error_problem(e, expected, expect[:at]) if expected == Strata::Rejected

    "rejected: #{e.message[0, 400]}"
  rescue Strata::Error => e
    return "raised #{e.class} at #{stage}: #{e.message}" unless expected && expect[:stage] == stage

    error_problem(e, expected, expect[:at])
  end

  # One edit of a case: its rows built by their row classes, and the
  # keywords of an edit from text, if any, passed as keywords.
  def apply(program, db, (operation, *args))
    rows, keywords = args.last.is_a?(Hash) ? [args[0...-1], args.last] : [args, {}]
    db.public_send(operation, *rows.map { |relation, columns| program[relation].row.new(**columns) }, **keywords)
  end

  def rows_problem(model, expected)
    expected.filter_map do |name, rows|
      actual = model.rows(name).map(&:to_h)
      "#{name} holds #{actual}, expected #{rows}" unless actual == rows
    end.first
  end

  def dump_problem(model, expected)
    text = Strata.dump(model.rows(expected[:relation]).to_a)
    "dumped #{text.inspect}, expected #{expected[:text].inspect}" unless text == expected[:text]
  end

  def answers_problem(actual, expected) =
    ("answered #{actual}, expected #{expected}" unless pairs(actual) == pairs(expected))

  def findings_problem(report, expect)
    actual = report.findings.zip(expect[:findings]).map do |finding, wanted|
      finding_hash(finding, at: wanted&.key?(:at), source: wanted&.key?(:source))
    end
    skipped = expect.fetch(:skipped, [])
    return "skipped #{report.skipped}, expected #{skipped}" unless report.skipped == skipped
    return "printable: #{report.findings.map(&:to_s).reject(&:ascii_only?)}" unless report.findings.map(&:to_s).all? { printable?(_1) }
    return nil if pairs(actual) == pairs(expect[:findings])

    "found\n  #{actual.map(&:inspect).join("\n  ")}\nexpected\n  #{expect[:findings].map(&:inspect).join("\n  ")}"
  end

  def printable?(text) = text.bytes.all? { (0x20..0x7E).cover?(_1) }

  # A finding as the hash a case writes (case.rb).
  def finding_hash(finding, at:, source:)
    hash = case finding
           in Strata::Violation then { violation: finding.label, bindings: finding.bindings, rows: finding.rows.map { row(_1) } }
           in Strata::Misfit then { misfit: row(finding.row), column: finding.column }
           in Strata::Dangling then { dangling: row(finding.row), columns: finding.columns, target: finding.target }
           in Strata::Duplicate then { duplicate: finding.relation, key: finding.key, rows: finding.rows.map { row(_1) } }
           in Strata::Missing then { missing: finding.relation, key: finding.key }
           in Strata::Restated then { restated: row(finding.row), first: [finding.first.line, finding.first.column] }
           in Strata::Failure then { failure: finding.operation, operands: finding.operands }
           end
    hash = hash.merge(at: [finding.location.line, finding.location.column]) if at
    source ? hash.merge(source: finding.location.source) : hash
  end

  def row(data) = [data.class.relation.name, data.to_h]

  # Hashes as lists of pairs, all through, so their order counts.
  def pairs(value)
    case value
    in Hash then value.map { |key, member| [key, pairs(member)] }
    in Array then value.map { pairs(_1) }
    else value
    end
  end

  def error_problem(error, expected, at)
    return "raised #{error.class}: #{error.message}, expected #{expected}" unless error.instance_of?(expected)
    return nil if at.nil? || [error.location&.line, error.location&.column] == at

    "raised at #{error.location}, expected #{at.join(':')}: #{error.message}"
  end
end

class TestStrataSpec < Minitest::Test
  REFERENCE = File.expand_path("../LANGUAGE.md", __dir__)
  RULES = File.read(REFERENCE).scan(/^\*\*(R\d+)\.\s/).flatten.map(&:to_sym).freeze
  GROUPS = StrataSpec.constants.grep(/_CASES\z/).sort.freeze
  CASES = GROUPS.flat_map { StrataSpec.const_get(_1) }.freeze

  def test_the_reference_numbers_its_rules_once_and_in_order
    refute_empty RULES
    assert_equal (1..RULES.size).map { :"R#{_1}" }, RULES
  end

  def test_every_case_file_defines_one_group_of_cases
    assert_equal CASE_FILES.size, GROUPS.size
    assert(GROUPS.all? { StrataSpec.const_get(_1).frozen? })
  end

  def test_every_rule_has_a_case
    assert_empty StrataSpecShape.uncovered(RULES, CASES)
  end

  def test_a_rule_without_a_case_is_reported
    assert_equal %i[R9999], StrataSpecShape.uncovered([*RULES, :R9999], CASES)
  end

  def test_every_case_names_a_rule_of_the_reference
    assert_empty CASES.map(&:rule).uniq - RULES
  end

  def test_every_case_is_a_case_with_a_unique_title
    assert CASES.all?(StrataSpec::Case)
    assert_empty CASES.map(&:title).tally.select { _2 > 1 }.keys
  end

  def test_every_case_has_a_valid_shape
    problems = CASES.flat_map do |kase|
      StrataSpecShape.problems(kase).map { "#{kase.rule} #{kase.title}: #{_1}" }
    end
    assert_empty problems, problems.join("\n")
  end

  def test_the_shape_check_rejects_malformed_cases
    base = { rule: :R1, title: "bad", rules: "" }
    [
      { expect: { rows: {}, findings: [] } },
      { expect: { findings: [{ misfit: [:a, {}] }] } },
      { expect: { findings: [{ misfit: [:a, {}], column: :x, at: [0, 1] }] } },
      { expect: { findings: [{ misfit: [:a, {}], column: :x, source: -1 }] } },
      { expect: { findings: [{ misfit: [:a, {}], column: :x, source: 0, at: [1, 1] }] } },
      { expect: { findings: [{ missing: :a, key: { "d" => 1 } }] } },
      { expect: { error: :ParseError } },
      { expect: { error: :Rejected, stage: :program } },
      { expect: { error: :ProgramError, stage: :program }, facts: ["r(x: 1).\n"] },
      { expect: { rows: {} }, query: { text: "a()", bindings: {} } },
      { expect: { rows: {} }, edits: [[:with]] },
      { expect: { rows: {} }, edits: [[:with, {}]] },
      { expect: { rows: {} }, edits: [[:with, { text: 1 }]] },
      { expect: { rows: {} }, edits: [[:with, { file: "r.facts" }]] },
      { expect: { rows: {} }, edits: [[:without, { text: "r(x: 1).\n" }]] },
      { expect: { rows: {} }, limits: { rows: 0 } },
      { expect: [] },
      { expect: { rows: {} }, rules: [] },
      { expect: { rows: {} }, rules: ["", 1] }
    ].each do |fields|
      refute_empty StrataSpecShape.problems(StrataSpec::Case.new(**base, **fields)), fields.inspect
    end
  end

  # Building the program is the front end's whole job: a case expecting an
  # error at the program stage raises it, with its location when the case
  # asserts one.
  def test_program_stage_errors_are_raised_as_the_cases_expect
    problems = CASES.select { _1.expect[:stage] == :program }.filter_map do |kase|
      StrataSpecRun.program_problem(kase)&.then { "#{kase.rule} #{kase.title}: #{_1}" }
    end
    assert_empty problems, problems.join("\n")
  end

  # Every other case's rules source is a valid program: its error, if any,
  # comes from a later stage.
  def test_every_other_case_builds_its_program
    problems = CASES.reject { _1.expect[:stage] == :program }.filter_map do |kase|
      Strata.program(text: kase.rules)
      nil
    rescue Strata::Error => e
      "#{kase.rule} #{kase.title}: #{e.class}: #{e.message}"
    end
    assert_empty problems, problems.join("\n")
  end

  # Every case past the program stage meets its expectation: rows,
  # findings, a query's answers, a dump, or an error at its stage.
  def test_cases_beyond_the_program_stage_meet_their_expectations
    problems = CASES.reject { _1.expect[:stage] == :program }.filter_map do |kase|
      StrataSpecRun.problem(kase)&.then { "#{kase.rule} #{kase.title}: #{_1}" }
    end
    assert_empty problems, problems.join("\n")
  end

  def test_a_case_with_a_wrong_expectation_is_reported
    kase = StrataSpec::Case.new(rule: :R19, title: "wrong", rules: "relation a(x: integer).\na(x: 1).\n",
                                expect: { rows: { a: [{ x: 2 }] } })
    refute_nil StrataSpecRun.problem(kase)
    wrong_finding = kase.with(expect: { findings: [{ missing: :a, key: {} }] })
    refute_nil StrataSpecRun.problem(wrong_finding)
    wrong_answers = kase.with(query: { text: "a(x:)", bindings: {} }, expect: { answers: [{ x: 2 }] })
    refute_nil StrataSpecRun.problem(wrong_answers)
  end
end
