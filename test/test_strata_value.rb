# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Which Ruby values are Strata values (LANGUAGE.md R10 and R56), at the
# edges of each condition. Expectations are written from the reference.

require "minitest/autorun"
require_relative "../lib/strata"

class StrataValueTest < Minitest::Test
  ACCEPTED = {
    "the largest integer" => 2**64 - 1,
    "the smallest integer" => -(2**64 - 1),
    "zero" => 0,
    "a symbol with digits and underscores" => :a_1,
    "a reserved word as a symbol" => :if,
    "a mixed-case symbol" => :hasOwnProperty,
    "a capitalised symbol" => :Ab,
    "a one-letter upper-case symbol" => :X,
    "a string holding tab, line feed and carriage return" => "a\tb\nc\r",
    "a string of exactly 65,536 bytes" => "a" * 65_536,
    "a US-ASCII string" => "abc".encode(Encoding::US_ASCII),
    "a UTF-8 string beyond ASCII" => "\u00e9\u4e2d",
    "the empty string" => ""
  }.freeze

  REFUSED = {
    "nil" => nil,
    "a Float" => 1.0,
    "an Integer of 2^64" => 2**64,
    "an Integer of -2^64" => -(2**64),
    "true" => true,
    "a symbol starting with an underscore" => :_a,
    "a symbol starting with a digit" => :"1a",
    "the empty symbol" => :"",
    "a symbol name followed by a line feed" => :"a\n",
    "a symbol with a hyphen" => :"a-b",
    "a symbol in UTF-16LE" => "a".encode(Encoding::UTF_16LE).to_sym,
    "a string holding NUL" => "a\x00",
    "a string holding escape" => "\e",
    "a string holding delete" => "\x7F",
    "a string of 65,537 bytes" => "a" * 65_537,
    "a binary string" => "a".b,
    "a string not valid UTF-8" => "\xFF".dup.force_encoding(Encoding::UTF_8),
    "a string in Shift_JIS" => "a".encode(Encoding::Shift_JIS),
    "a string in UTF-16LE" => "a".encode(Encoding::UTF_16LE)
  }.freeze

  def test_strata_values_are_returned_unchanged
    ACCEPTED.each { |title, value| assert_same value, Strata::Value.check(value), title }
  end

  def test_other_values_raise_value_error_carrying_the_value
    REFUSED.each do |title, value|
      error = assert_raises(Strata::ValueError, title) { Strata::Value.check(value) }
      assert value.equal?(error.value), title
      assert_match(/not a Strata value\z/, error.message, title)
    end
  end

  def test_a_refused_object_is_described_by_its_class_not_printed
    secret = Struct.new(:token).new("hunter2")
    error = assert_raises(Strata::ValueError) { Strata::Value.check(secret) }
    refute_match(/hunter2/, error.message)
  end
end
