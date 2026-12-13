# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# The property of join (LANGUAGE.md R65): for generated lists of strings,
# and of symbols, with repeats, and a generated separator, the engine's
# join equals a reference written here without the engine's order (the
# texts sorted by their arrays of code points and joined), or the
# Failure with the reference's byte count when that passes 65,536; and
# stating the rows in another order gives the same result. Each list is
# stated as rows with a distinct second column, so repeats are distinct
# rows. The seeded failure is a fold that joins in the order solutions
# arrive. The seed is printed with every failure; STRATA_SEED repeats a
# run.

require "minitest/autorun"
require_relative "../lib/strata"

# A join fold that keeps its values in the order solutions arrive while
# `on` is set: the seeded failure of the property.
module StrataArrivalJoin
  class << self
    attr_accessor :on
  end

  private def ordered(values) = StrataArrivalJoin.on ? values : super
end
Strata::Plan::Fold.prepend(StrataArrivalJoin)

class TestStrataJoin < Minitest::Test
  SEED = Integer(ENV.fetch("STRATA_SEED", Random.new_seed % (2**32)))
  LISTS = 60
  MAX_BYTES = 65_536

  # What generated texts are made of: letters of both cases, so a prefix
  # and case decide orders; a space and a quote, below the letters; a
  # backslash between the cases; characters of two and three bytes.
  PIECES = ["a", "b", "B", "ab", " ", "\"", "\\", "\u00e9", "\u4e2d"].freeze
  FIRSTS = %w[a b c A B C].freeze
  NAME_CHARS = [*FIRSTS, "_", "1"].freeze
  SEPARATORS = ["", ", ", " | ", "\u00e9", "\"\\"].freeze

  Sample = Data.define(:type, :values, :separator)

  # A list drawn from a small pool, so values repeat; now and then a
  # value long enough that a few of them pass the limit together.
  def sample(random)
    type = %i[string symbol].sample(random:)
    pool = Array.new(1 + random.rand(4)) { value(type, random) }
    Sample.new(type:, values: Array.new(random.rand(7)) { pool.sample(random:) }, separator: SEPARATORS.sample(random:))
  end

  def value(type, random)
    long = random.rand(6).zero?
    case type
    in :string then long ? "y" * (20_000 + random.rand(20_000)) : Array.new(random.rand(4)) { PIECES.sample(random:) }.join
    in :symbol
      rest = long ? "y" * (20_000 + random.rand(20_000)) : Array.new(random.rand(3)) { NAME_CHARS.sample(random:) }.join
      :"#{FIRSTS.sample(random:)}#{rest}"
    end
  end

  def reference(sample)
    texts = sample.values.map(&:to_s).sort_by(&:codepoints)
    bytes = texts.sum(&:bytesize) + (sample.separator.bytesize * [texts.size - 1, 0].max)
    bytes > MAX_BYTES ? [[:join, [bytes]]] : [texts.join(sample.separator)]
  end

  # The engine's join of the values stated in the order given, each row
  # numbered by its place: the result, or the failures' operations and
  # operands.
  def engine(sample, values)
    facts = values.each_with_index.map { "item(k: #{_2}, w: #{Strata::Syntax.literal(_1)})." }
    text = ["relation item(k: integer, w: #{sample.type}).", "relation out(s: string).", *facts,
            "out(s:) if s = join(w, #{Strata::Syntax.literal(sample.separator)}) { item(w:) }."].join("\n")
    database = Strata.program(text:).database
    findings = database.check.findings
    return findings.map { [_1.operation, _1.operands] } unless findings.empty?

    database.check!.rows(:out).map(&:s)
  end

  # The seeds whose engine join differs from the reference in either of
  # two orders of the rows.
  def disagreeing
    Array.new(LISTS) { SEED + _1 }.reject do |seed|
      random = Random.new(seed)
      sample = sample(random)
      expected = reference(sample)
      [sample.values, sample.values.shuffle(random:)].all? { engine(sample, _1) == expected }
    end
  end

  def test_join_equals_the_reference_in_every_order
    assert_empty disagreeing, "seed #{SEED}"
  end

  def test_a_join_in_the_order_solutions_arrive_is_caught
    StrataArrivalJoin.on = true
    refute_empty disagreeing, "seed #{SEED}"
  ensure
    StrataArrivalJoin.on = false
  end

  # R10: a string value is UTF-8, so a join of nothing or of ASCII text
  # is too.
  def test_a_join_result_is_utf_8_when_empty_or_ascii
    [[], %i[a b], ["", ""]].each do |values|
      sample = Sample.new(type: values.first.is_a?(String) ? :string : :symbol, values:, separator: "")
      result = engine(sample, values)
      assert_equal [Encoding::UTF_8], result.map(&:encoding), values.inspect
    end
  end

  # Kept values with an empty separator: an empty text adds nothing.
  def test_empty_texts_with_an_empty_separator_join_to_the_others
    sample = Sample.new(type: :string, values: ["", "b", "", "a", ""], separator: "")
    assert_equal ["ab"], engine(sample, sample.values)
    assert_equal [",,,a,b"], engine(sample.with(separator: ","), sample.values)
  end

  def test_a_join_variable_outside_the_braces_is_named_with_the_join
    error = assert_raises(Strata::ProgramError) do
      Strata.program(text: "relation a(w: string).\nrelation h(s: string).\nh(s:) if a(w:), s = join(w, \", \") { a(w:) }.\n")
    end
    assert_includes error.message, "w of join(w, \", \") occurs outside the braces"
  end

  def test_the_samples_reach_both_types_repeats_the_limit_and_no_values
    samples = Array.new(LISTS) { sample(Random.new(SEED + _1)) }
    assert samples.any? { _1.type == :symbol } && samples.any? { _1.type == :string }, "seed #{SEED}"
    assert samples.any? { _1.values.uniq.size < _1.values.size }, "seed #{SEED}"
    assert samples.any? { reference(_1).first.is_a?(Array) }, "seed #{SEED}"
    assert samples.any? { _1.values.empty? }, "seed #{SEED}"
  end
end
