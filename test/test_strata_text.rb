# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# The property of replace and capital (LANGUAGE.md R37, R39): for
# generated s, t, u and sep over a small alphabet, t not empty, the
# engine's replace(s, t, u) and capital(s, sep) equal a reference
# written here as a literal scan of occurrences, and so does
# replace(capital(s, sep), sep, u) for a non-empty sep holding no
# upper-case letter (docs/design-labels-blocks-and-text.md section 4.6).
# A result over 65,536 bytes is the Failure with its operands. The seeded
# failures are a replace through gsub with u as a template, a replace
# through split, and a capital through upcase; a few fixed samples
# beside the generated ones meet each of them, and the size limit, in
# every run. The seed is printed with every failure; STRATA_SEED repeats
# a run.

require "minitest/autorun"
require_relative "../lib/strata"

# Wrong implementations of replace and capital, each used while `fault`
# names it: the seeded failures of the property. Each keeps the engine's
# decision to fail and changes only the text it gives.
module StrataSeededText
  class << self
    attr_accessor :fault
  end

  def replaced(s, t, u)
    case StrataSeededText.fault
    in :gsub then super && s.gsub(t, u)
    in :split then super && s.split(t, -1).join(u)
    else super
    end
  end

  def capitalised(s, sep)
    return super unless StrataSeededText.fault == :upcase

    pieces(s, sep).map { _1.sub(/\A./, &:upcase) }.join(sep)
  end
end
Strata::Expressions.singleton_class.prepend(StrataSeededText)

class TestStrataText < Minitest::Test
  SEED = Integer(ENV.fetch("STRATA_SEED", Random.new_seed % (2**32)))
  SAMPLES = 200
  MAX_BYTES = 65_536

  # What generated texts are made of: both cases of one letter, the
  # separators a name uses, a space, which split treats apart, a
  # backslash and a digit, which a replacement template reads, and a
  # two-byte letter that upcase maps and upper does not.
  ALPHABET = ["a", "A", "_", "-", " ", "\\", "0", "\u00e9"].freeze
  # A short s: the alphabet with a second space, so s often starts with
  # one.
  S_CHARS = [*ALPHABET, " "].freeze
  # A long s repeats a block of ASCII characters, so the reference's
  # character offsets stay cheap; the spec cases hold the long multibyte
  # texts.
  LONG_CHARS = ALPHABET.select(&:ascii_only?).freeze
  # The pieces of a replacement, the template reference \0 among them.
  U_PIECES = [*ALPHABET, "\\0"].freeze

  Sample = Data.define(:s, :t, :u, :sep)

  # Samples every run holds beside the generated ones: one each that the
  # split, gsub and upcase faults get wrong, and replaces just over and
  # exactly at the size limit.
  FIXED = [
    Sample.new(s: " a  b", t: " ", u: "_", sep: "_"),
    Sample.new(s: "x_y", t: "_", u: "\\0", sep: "_"),
    Sample.new(s: "a_\u00e9b", t: "_", u: "-", sep: "_"),
    Sample.new(s: "a" * 32_769, t: "a", u: "aa", sep: "-"),
    Sample.new(s: "a" * 32_768, t: "a", u: "aa", sep: "a")
  ].freeze

  def text(random, max:, from:) = Array.new(random.rand(max + 1)) { from.sample(random:) }.join

  # A non-empty text that, more often than not, occurs in source: a
  # prefix of it, another piece of it, or a single character of the
  # alphabet.
  def pattern(random, source)
    start = random.rand([source.length, 1].max)
    case random.rand(4)
    in 0 unless source.empty? then source[0, 1 + random.rand(2)]
    in 1 unless source.empty? then source[start, 1 + random.rand(2)]
    in 2 then ALPHABET.sample(random:)
    else "#{ALPHABET.sample(random:)}#{text(random, max: 2, from: ALPHABET)}"
    end
  end

  # Now and then a long s, a short block repeated, so a replace with a
  # longer u passes the size limit and another stays within it. t and
  # sep are drawn from the short s or the block.
  def sample(random)
    long = random.rand(8).zero?
    source = long ? "#{LONG_CHARS.sample(random:)}#{text(random, max: 2, from: LONG_CHARS)}" : text(random, max: 8, from: S_CHARS)
    s = long ? source * ((40_000 + random.rand(25_000)) / source.bytesize) : source
    sep = random.rand(4).zero? ? "" : pattern(random, source)
    Sample.new(s:, t: pattern(random, source), u: text(random, max: 3, from: U_PIECES), sep:)
  end

  # Each sample, the fixed ones first, with what the reference says of
  # it, computed once a test.
  def cases =
    @cases ||= [*FIXED, *Array.new(SAMPLES) { sample(Random.new(SEED + _1)) }].map { [_1, expected(_1)] }

  # The reference: occurrences found from the left, each search starting
  # where the last one ends, by a loop over String#index; an empty
  # separator returns s as its one piece before the loop, which would
  # not end.
  def scan(s, t)
    return [s] if t.empty?

    pieces = []
    from = 0
    while (at = s.index(t, from))
      pieces << s[from...at]
      from = at + t.length
    end
    pieces << s[from..]
  end

  def capital_pieces(s, sep) = scan(s, sep).map { _1.empty? ? _1 : _1[0].tr("a-z", "A-Z") + _1[1..] }

  # A rule's whole outcome: its one row's value, or its one Failure.
  def within(text, operands) =
    text.bytesize > MAX_BYTES ? { findings: [[:replace, operands]] } : { rows: [text] }

  # What the reference says each rule gives; composed only where R37
  # says the composition holds.
  def expected(sample)
    s, t, u, sep = sample.to_h.values_at(:s, :t, :u, :sep)
    capitalised = capital_pieces(s, sep)
    { replace: within(scan(s, t).join(u), [s, t, u]), capital: { rows: [capitalised.join(sep)] },
      composed: (within(capitalised.join(u), [capitalised.join(sep), sep, u]) if composable?(sep)) }.compact
  end

  def composable?(sep) = !sep.empty? && !sep.match?(/[A-Z]/)

  # Each property's rule, deriving the one value of its program.
  RULES = {
    replace: "out(v: replace(s, t, u)) if job(s:, t:, u:).",
    capital: "out(v: capital(s, sep)) if job(s:, sep:).",
    composed: "out(v: replace(capital(s, sep), sep, u)) if job(s:, sep:, u:)."
  }.freeze

  # The engine's outcome of each named rule, each in a program of its
  # own: every row's value, or every finding's operation and operands.
  def engine(sample, names)
    fact = "job(#{sample.to_h.map { "#{_1}: #{Strata::Syntax.literal(_2)}" }.join(', ')})."
    names.to_h do |name|
      text = ["relation job(s: string, t: string, u: string, sep: string).", "relation out(v: string).", fact,
              RULES.fetch(name)].join("\n")
      [name, value(Strata.program(text:).database)]
    end
  end

  def value(database)
    findings = database.check.findings
    return { rows: database.check!.rows(:out).map(&:v) } if findings.empty?

    { findings: findings.map { [_1.operation, _1.operands] } }
  end

  # The samples on which the engine and the reference disagree, each
  # text cut short so a failure message stays readable.
  def disagreeing =
    cases.reject { |sample, want| engine(sample, want.keys) == want }
         .map { |sample, _| sample.to_h.transform_values { _1.length > 20 ? "#{_1[0, 20]}...(#{_1.length})" : _1 } }

  def test_replace_and_capital_equal_the_literal_scan
    assert_empty disagreeing, "seed #{SEED}"
  end

  def test_a_replace_reading_u_as_a_template_is_caught
    StrataSeededText.fault = :gsub
    refute_empty disagreeing, "seed #{SEED}"
  ensure
    StrataSeededText.fault = nil
  end

  def test_a_replace_through_split_is_caught
    StrataSeededText.fault = :split
    refute_empty disagreeing, "seed #{SEED}"
  ensure
    StrataSeededText.fault = nil
  end

  def test_a_capital_through_upcase_is_caught
    StrataSeededText.fault = :upcase
    refute_empty disagreeing, "seed #{SEED}"
  ensure
    StrataSeededText.fault = nil
  end

  def test_the_fixed_samples_reach_the_limit_on_both_sides
    fixed = cases.first(FIXED.size)
    assert(fixed.any? { |_, want| want[:replace] in { findings: } })
    assert(fixed.any? { |_, want| (want[:replace] in { rows: [text] }) && text.bytesize == MAX_BYTES })
  end

  # The generated samples alone reach templates, pieces starting with a
  # wide letter, compositions and long texts within the limit, each
  # expected many times a run. A leading space with t " " is rarer, and
  # a fixed sample holds it.
  def test_the_generated_samples_reach_templates_wide_letters_compositions_and_long_texts
    list = cases.drop(FIXED.size).map(&:first)
    assert list.any? { _1.u.include?("\\0") && _1.s.include?(_1.t) }, "seed #{SEED}"
    assert list.any? { |x| scan(x.s, x.sep).any? { _1.start_with?("\u00e9") } }, "seed #{SEED}"
    assert list.any? { composable?(_1.sep) && _1.s.include?(_1.sep) }, "seed #{SEED}"
    assert cases.drop(FIXED.size).any? { |x, want| x.s.bytesize > 10_000 && want[:replace].key?(:rows) }, "seed #{SEED}"
  end
end
