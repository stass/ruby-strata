# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# The fact reader (lib/strata/fact_reader.rb) against the general path:
# on random facts sources, plain and mutated into malformed ones, a
# database's rows, or its error with message and location, are those
# Parser and Facts give, and wherever the reader reads a source it reads
# what Parser does. Its seeded failure: a reader that lets a minus stand
# apart from its integer. The generator's seed is printed with every
# failure; STRATA_SEED repeats a run.

require "minitest/autorun"
require_relative "../lib/strata"

class StrataFactReaderTest < Minitest::Test
  RULES = <<~DL
    relation p(a: symbol, b: integer, c: string).
    relation q(k: symbol, v: -100..100).
  DL
  PROGRAM = Strata.program(text: RULES)
  SEED = Integer(ENV.fetch("STRATA_SEED", Random.new_seed % (2**32)))
  RUNS = 400
  COLUMNS = { p: %w[a b c], q: %w[k v] }.freeze
  VALUES = [":s", ":s_1", ":hasOwnProperty", ":S", "0", "42", "0x1F", "0o17", "0b101", "-3", "-0x10", '"text"', '"a\\"b\\\\"',
            '"x\\n\\t\\r"', "\"\u00e9\"", '"j" "oined"', "\"j\" # c\n \"x\"", "18446744073709551615",
            "\"\"\"\n  t \\\\ \"q\" # x\n\n  \"\"\"", "\"\"\"\r\n  a\r\n  \"\"\" \"j\"",
            "\"\"\">\n  f \\\\ \"q\" # x\n    \tg  \n  \"\"\"", "\"\"\">\r\n\ta\r\r\n\t\tb\r\n\t\"\"\" \"j\""].freeze
  # Values a fact may not hold, each close to one it may.
  MALFORMED = ["- 3", "--3", "-\n3", "1+2", "(1)", "x", "-:s", "0x", "0b2", "01", "12a", "18446744073709551616",
               '"\q"', '"open',
               "\"\"\"\n x\n  \"\"\"", "\"\"\" x\n\"\"\"", "\"\"\"\n  y \"\"\"\n\"\"\"", "\"\"\"\n  open",
               "\"\"\">\n  a\n\n  b\n  \"\"\"", "\"\"\">\r\n  a\r\n \t\r\n  \"\"\"", "\"\"\" >\n  a\n  \"\"\"",
               "\"a\nb\"", "\"\x01\"", "\"#{'x' * 65_537}\"", ":", ":1a", ":_a", "if"].freeze
  # Text a plain fact never holds, or holds elsewhere.
  JUNK = [*MALFORMED, "not", "mod", "..", ".", "{", "}", ",", ")", "(", "\u00e9", "%", "relation", "r(", "a:", "A",
          "z:", "p", "q", "-", "a::s"].freeze
  RESERVED = %w[if not mod].freeze
  TRIVIA = ["", " ", "  ", "\n", "\t", "\r\n", " # note\n", "\n\n"].freeze

  # A reader that also takes `- 3` for -3, which R6 forbids.
  class LaxReader < Strata::FactReader
    private

    def negative
      @scanner.pos += 1
      skip_trivia
      unread unless DIGIT.cover?(@text.getbyte(@scanner.pos))
      -integer(@scanner.scan(NUMERAL)).first
    end
  end

  def test_the_reader_agrees_with_the_general_path
    cases = random_cases(RUNS)
    problems = cases.filter_map { |seed, sources| disagreement(sources)&.then { "seed #{seed}: #{_1}" } }
    assert_empty problems, "STRATA_SEED=#{SEED}\n#{problems.first(5).join("\n")}"
    read = cases.count { |_, sources| Strata::FactReader.read(sources) }
    assert_operator read, :>=, RUNS / 10, "the reader read only #{read} of #{RUNS} cases"
  end

  # The seeded failure: a reader taking `- 3` reads sources Parser
  # refuses, which the check reports on a fixed case and on random ones.
  def test_the_check_catches_a_reader_that_reads_too_much
    sources = [source("p(a: :s, b: -3, c: \"x\").\n"), source("p(a: :t, b: - 3, c: \"y\").\n")]
    assert_nil disagreement(sources)
    refute_nil disagreement(sources, reader: LaxReader)
    caught = random_cases(5 * RUNS).count { |_, random_sources| disagreement(random_sources, reader: LaxReader) }
    assert_operator caught, :>=, 1, "STRATA_SEED=#{SEED}"
  end

  def test_a_database_reads_plain_and_malformed_sources_alike
    plain = PROGRAM.database(text: "p(a: :s, b: -0x10, c: \"j\" \"oined\") { q(v: 7). }\n")
    assert_equal [{ a: :s, b: -16, c: "joined" }], plain.rows(:p).map(&:to_h)
    assert_equal [{ k: :s, v: 7 }], plain.rows(:q).map(&:to_h)
    error = assert_raises(Strata::ParseError) { PROGRAM.database(text: ["p(a: :s, b: 1, c: \"x\").", "p(a: :t, b: - 1, c: \"x\")."]) }
    assert_equal "(text):1:13: a fact holds constants only", error.message
  end

  def test_a_database_names_its_text_sources_in_errors_and_defaults_to_text
    bad = ["p(a: :s, b: 1, c: \"x\").", "p(a: :t, b: - 1, c: \"x\")."]
    named = assert_raises(Strata::ParseError) { PROGRAM.database(text: bad, name: "facts.dl") }
    assert_equal "facts.dl:1:13: a fact holds constants only", named.message
    each = assert_raises(Strata::ParseError) { Strata.database(PROGRAM, text: bad, name: %w[a.dl b.dl]) }
    assert_equal "b.dl:1:13: a fact holds constants only", each.message
    good = bad.map { _1.sub("- 1", "1") }
    assert_equal %w[a.dl b.dl], PROGRAM.database(text: good, name: %w[a.dl b.dl]).sources.last(2)
    assert_equal %w[(text) (text)], PROGRAM.database(text: good).sources.last(2)
    assert_raises(Strata::ValueError) { PROGRAM.database(text: bad, name: %w[a.dl]) }
    assert_raises(Strata::ValueError) { PROGRAM.database(text: bad, name: nil) }
  end

  private

  def source(text, order: 0) = Strata::Source.new(name: "f#{order}.dl", text: text.dup.force_encoding(Encoding::UTF_8).freeze, order:)

  def random_cases(count) = Array.new(count) { SEED + _1 }.map { [_1, sources(_1)] }

  # nil when the reader reads the sources exactly when Parser does, and
  # then reads what Parser does, and a database's rows or error are the
  # general path's; else what differs.
  def disagreement(sources, reader: Strata::FactReader)
    general = outcome { Strata::Facts.of(Strata::Parser.parse(sources, role: :facts)) }
    read = reader.read(sources)
    return "read #{read.inspect[0, 300]}, Parser gives #{general.inspect[0, 300]}" if read && read != general
    return "the reader gave up where Parser reads #{general.inspect[0, 300]}" if !read && general.is_a?(Array)

    rows = ->(statings) { Strata::Facts.new(PROGRAM.relations).call(statings) }
    fast = outcome { rows.call(read || Strata::Facts.of(Strata::Parser.parse(sources, role: :facts))) }
    slow = outcome { rows.call(Strata::Facts.of(Strata::Parser.parse(sources, role: :facts))) }
    "rows or error #{fast.inspect[0, 300]}, general #{slow.inspect[0, 300]}" unless fast == slow
  end

  # The block's value, or its error as text.
  def outcome
    yield
  rescue Strata::Error => e
    "#{e.class}: #{e.message}"
  end

  # One to three sources of random facts and blocks, one in two mutated,
  # now and then ending in a comment with no line feed.
  def sources(seed)
    random = Random.new(seed)
    Array.new(random.rand(1..3)) do |order|
      tokens = Array.new(random.rand(1..5)) { statement(random) }.flatten
      random.rand(3).times { mutate(tokens, random) } if random.rand(2).zero?
      ending = random.rand(8).zero? ? "# end" : ""
      source("#{tokens.map { "#{_1}#{TRIVIA.sample(random:)}" }.join}#{ending}", order:)
    end
  end

  def statement(random)
    head = atom(:p, random)
    return [*head, "."] if random.rand(3).positive?

    inner = Array.new(random.rand(3)) { [*atom(:q, random, skip: random.rand(5).zero? ? nil : "k"), "."] }
    [*head, "{", *inner.flatten, "}"]
  end

  # An atom of the relation as tokens: its columns in random order, now
  # and then one missing, unknown, reserved or given twice, or a reserved
  # word for its name.
  def atom(relation, random, skip: nil)
    columns = (COLUMNS.fetch(relation) - [skip]).shuffle(random:)
    case random.rand(30)
    when 0 then columns.pop
    when 1 then columns << "zz"
    when 2 then columns << columns.first if columns.any?
    when 3 then columns << RESERVED.sample(random:)
    end
    args = columns.flat_map { ["#{_1}:", value(random), ","] }[0...-1]
    name = random.rand(40).zero? ? RESERVED.sample(random:) : relation.to_s
    [name, "(", *args, ")"]
  end

  def value(random) = (random.rand(40).zero? ? MALFORMED : VALUES).sample(random:)

  def mutate(tokens, random)
    return if tokens.empty?

    index = random.rand(tokens.size)
    case random.rand(4)
    when 0 then tokens[index] = JUNK.sample(random:)
    when 1 then tokens.delete_at(index)
    when 2 then tokens.insert(index, tokens[index])
    else tokens.insert(index, JUNK.sample(random:))
    end
  end
end
