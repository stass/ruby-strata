# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Printing rows as facts (LANGUAGE.md R61, docs/design.md section 5.7):
# hand-written cases from the reference, and the property that parsing a
# dump gives the rows back, on random rows of every column kind, misfit
# values, escapes and characters beyond ASCII included, with its seeded
# failure: a dump that writes a backslash unescaped. The generator's seed
# is printed with every failure; STRATA_SEED repeats a run.

require "minitest/autorun"
require_relative "../lib/strata"

class StrataDumpTest < Minitest::Test
  RULES = <<~DL
    relation base(a: 0o0..0o777).
    relation reg(id: symbol, addr: 0x0..0xFFFFFFFFFFFFFFFF, n: -0o10..0o10, bits: 0b0..0b1111,
                 d: -9..9, s: string, b: base, w: integer).
    relation note(text: string).
  DL
  PROGRAM = Strata.program(text: RULES)
  SEED = Integer(ENV.fetch("STRATA_SEED", Random.new_seed % (2**32)))
  RUNS = 200
  CHARACTERS = ["a", "Z", "0", " ", '"', "\\", "\n", "\t", "\r", "#", ")", "(", ".", ",", ":", "%",
                "\u00e9", "\u0085", "\u2028", "\u4e2d", "\u{1F600}"].freeze
  DUMP = Strata.method(:dump)

  def row(relation, **columns) = PROGRAM[relation].row.new(**columns)

  def test_dump_writes_one_fact_a_line_with_columns_in_declaration_order
    text = Strata.dump([row(:note, text: "hi")])
    assert_equal %(note(text: "hi").\n), text
  end

  def test_dump_of_no_rows_is_empty
    assert_equal "", Strata.dump([])
  end

  def test_dump_groups_relations_by_name_and_orders_rows_by_value
    rows = [row(:note, text: "b"), row(:base, a: 9), row(:note, text: "a"), row(:base, a: 8)]
    assert_equal %(base(a: 0o10).\nbase(a: 0o11).\nnote(text: "a").\nnote(text: "b").\n), Strata.dump(rows)
  end

  def test_dump_writes_a_misfit_value_in_its_own_type
    rows = [row(:base, a: "seven"), row(:base, a: :x), row(:base, a: 3)]
    assert_equal %(base(a: 0o3).\nbase(a: :x).\nbase(a: "seven").\n), Strata.dump(rows)
  end

  def test_dump_writes_characters_beyond_ascii_as_themselves
    assert_equal %(note(text: "\u00e9\u0085\u{1F600}").\n), Strata.dump([row(:note, text: "\u00e9\u0085\u{1F600}")])
  end

  def test_dump_writes_a_row_given_twice_twice
    assert_equal %(base(a: 0o1).\nbase(a: 0o1).\n), Strata.dump([row(:base, a: 1), row(:base, a: 1)])
  end

  def test_dump_keeps_two_programs_relations_of_one_name_apart
    hex = Strata.program(text: "relation base(a: 0x0..0xff).\n")[:base].row
    text = Strata.dump([row(:base, a: 3), hex.new(a: 2), row(:base, a: 1)])
    assert_includes [%(base(a: 0o1).\nbase(a: 0o3).\nbase(a: 0x2).\n), %(base(a: 0x2).\nbase(a: 0o1).\nbase(a: 0o3).\n)], text
  end

  def test_dump_refuses_anything_but_a_row
    error = assert_raises(Strata::ValueError) { Strata.dump([row(:base, a: 1), { a: 1 }]) }
    assert_match(/Hash is not a row/, error.message)
    assert_raises(Strata::ValueError) { Strata.dump([Data.define(:a).new(a: 1)]) }
  end

  # R8, R61: a value read from a folded block dumps quoted, and the dump
  # reads back to the same row.
  def test_a_folded_value_dumps_quoted_and_reads_back
    rows = PROGRAM.database(text: "note(text: \"\"\">\n  say \"hi\"\t\\\n    then go\n  \"\"\").\n").rows(:note).to_a
    assert_equal ["say \"hi\"\t\\ then go"], rows.map(&:text)
    assert_equal %(note(text: "say \\"hi\\"\\t\\\\ then go").\n), Strata.dump(rows)
    assert_nil round_trip_problem(rows)
  end

  def test_parsing_a_dump_gives_the_rows_back
    problems = Array.new(RUNS) { SEED + _1 }.filter_map { |seed| round_trip_problem(rows(seed))&.then { "seed #{seed}: #{_1}" } }
    assert_empty problems, "STRATA_SEED=#{SEED}\n#{problems.first(5).join("\n")}"
  end

  # The seeded failure: a dump writing each backslash unescaped no longer
  # gives the rows back.
  def test_the_round_trip_check_catches_a_dump_that_loses_an_escape
    unescaped = ->(rows) { Strata.dump(rows).gsub("\\\\", "\\") }
    rows = [row(:note, text: "a\\b"), row(:note, text: "\\")]
    assert_nil round_trip_problem(rows)
    refute_nil round_trip_problem(rows, dump: unescaped)
  end

  private

  # nil when a facts source holding the dump of the rows states exactly
  # their distinct rows, and dumping those writes the same text; otherwise
  # what differs.
  def round_trip_problem(rows, dump: DUMP)
    text = dump.call(rows)
    database = PROGRAM.database(text:)
    back = PROGRAM.relations.keys.flat_map { database.rows(_1).to_a }
    return "parsed back as #{back.inspect[0, 300]} from #{text[0, 300].inspect}" unless back.tally == rows.uniq.tally
    return "dumped again as #{DUMP.call(back)[0, 300].inspect}" unless DUMP.call(back) == DUMP.call(rows.uniq)

    nil
  rescue Strata::Error => e
    "#{e.class}: #{e.message} from #{text[0, 300].inspect}"
  end

  # Random rows of every relation: values at the edges of each column's
  # type, and one value in five of another base type (a misfit, R20).
  def rows(seed)
    random = Random.new(seed)
    Array.new(random.rand(12)) do
      relation = PROGRAM.relations.values.sample(random:)
      relation.row.new(**relation.columns.to_h { [_1.name, value(random, _1.base)] })
    end
  end

  def value(random, base)
    base = %i[integer symbol string].sample(random:) if random.rand(5).zero?
    case base
    in :integer then [0, 1, -1, 2**64 - 1, -(2**64 - 1), random.rand(-1000..1000), random.rand(2**64)].sample(random:)
    in :symbol then [:a, :if, :not, :mod, :relation, :"x_#{random.rand(100)}", :z9_, :hasOwnProperty, :Has, :X_1].sample(random:)
    in :string then Array.new(random.rand(8)) { CHARACTERS.sample(random:) }.join
    end
  end
end
