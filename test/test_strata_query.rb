# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Queries on a model (LANGUAGE.md R58, R60; docs/design.md section 5.4):
# what a query returns, where its errors are located and how it counts
# toward the limits of the check that made its model. The answers are
# written from the reference; test/spec holds the language's cases.

require "minitest/autorun"
require_relative "../lib/strata"

class StrataQueryTest < Minitest::Test
  RULES = <<~'DL'
    relation register(id: symbol, width: 1..64, note: string).
    relation wide(id: symbol).
    wide(id:) if register(id:, width: w), w > 8.
  DL

  FACTS = <<~'DL'
    register(id: :tv, width: 16, note: "tv").
    register(id: :mouse, width: 16, note: "mouse").
    register(id: :status, width: 8, note: "status").
  DL

  def model(limits: Strata::Limits.new) = Strata.program(text: RULES).database(text: FACTS).check!(limits:)

  def test_a_query_returns_an_enumerator_of_data_named_by_its_variables
    answers = model.query("register(id:, width: w), w > min", min: 8)
    assert_kind_of Enumerator, answers
    first = answers.first
    assert_kind_of Data, first
    assert_equal %i[id w], first.class.members
    assert_equal [[:mouse, 16], [:tv, 16]], answers.map { [_1.id, _1.w] }
  end

  def test_answers_of_queries_with_the_same_members_compare_equal
    m = model
    assert_equal m.query("register(id:, width: 16)").to_a, m.query("register(width: 16, id:)").to_a
  end

  def test_a_keyword_of_another_type_than_its_variable_is_a_program_error
    error = assert_raises(Strata::ProgramError) { model.query("register(id:, width: w)", w: :wide) }
    assert_equal "(query):1:1: keyword w is symbol, variable w is integer", error.message
  end

  def test_a_keyword_named_by_nil_or_false_names_no_variable
    [nil, false].each do |key|
      error = assert_raises(Strata::ProgramError) { model.query("register(id:, width: w)", **{ key => 7 }) }
      assert_includes error.message, "names no variable of the query"
    end
  end

  def test_a_query_reads_derived_relations
    assert_equal [{ id: :mouse }, { id: :tv }], model.query("wide(id:)").map(&:to_h)
  end

  def test_a_string_keyword_binds_its_characters
    assert_equal [{ id: :tv }], model.query("register(id:, note: n)", n: "tv").map(&:to_h)
  end

  def test_query_text_is_never_evaluated_as_ruby
    answers = model.query('register(id: :tv), s = cat("#{", "1 + 1}")').map(&:to_h)
    assert_equal [{ s: '#{1 + 1}' }], answers
  end

  def test_a_query_crossing_the_step_limit_raises_limit_error_at_the_query
    limited = model(limits: Strata::Limits.new(steps: 3))
    error = assert_raises(Strata::LimitError) { limited.query("register(id:, width: w), register(width: w, note: n)") }
    assert_equal "(query):1:1: the query runs past the check's limit of 3 steps", error.message
    assert_equal ["(query)", 1, 1], [error.location.file, error.location.line, error.location.column]
  end

  def test_a_query_is_located_at_its_first_literal
    error = assert_raises(Strata::ProgramError) { model.query("  nope(x:)") }
    assert_equal ["(query)", 1, 3], [error.location.file, error.location.line, error.location.column]
  end

  # The check derives two rows and counts at least three steps; a query
  # counts its own steps from zero against the same limits.
  def test_a_query_counts_its_steps_from_zero
    limited = model(limits: Strata::Limits.new(steps: 4))
    assert_equal 3, limited.query("register(id:)").count
    assert_equal 3, limited.query("register(id:)").count
  end

  def test_a_query_text_that_is_not_a_string_raises_value_error
    [5, nil, BasicObject.new].each do |text|
      error = assert_raises(Strata::ValueError) { model.query(text) }
      assert text.equal?(error.value)
    end
  end

  def test_limits_is_a_keyword_like_any_other
    error = assert_raises(Strata::ProgramError) { model.query("register(id:)", limits: 1000) }
    assert_equal "(query):1:1: keyword limits names no variable of the query", error.message
  end
end
