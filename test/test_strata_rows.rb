# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Reading rows from a model and a database (docs/design.md sections 5.2,
# 5.3 and 5.9): rows, fetch and find by a pattern of column values, the
# rows as Data of their relation's row class in R11's order, and the
# errors a read raises. Expectations are written from the design.

require "minitest/autorun"
require_relative "../lib/strata"

class StrataRowsTest < Minitest::Test
  RULES = <<~'DL'
    relation device(name: symbol).
    relation register(id: symbol, device: device, address: 0x0..0xFFFFFF, width: 1..64, note: string).
    relation wide(id: symbol).
    wide(id:) if register(id:, width: w), w > 8.
    device(name: :iob).
    device(name: :disk).
  DL

  FACTS = <<~'DL'
    register(id: :reg_tv_mode, device: :iob, address: 0x10, width: 16, note: "tv").
    register(id: :reg_mouse_y, device: :iob, address: 0x0C, width: 16, note: "mouse").
    register(id: :reg_status, device: :disk, address: 0x20, width: 8, note: "status").
  DL

  def database = Strata.program(text: RULES).database(text: FACTS)
  def model = database.check!

  def test_rows_is_an_enumerator_of_row_data_in_the_relations_order
    m = model
    rows = m.rows(:register)
    assert_kind_of Enumerator, rows
    assert_equal %i[reg_mouse_y reg_status reg_tv_mode], rows.map(&:id)
    assert_instance_of m.program[:register].row, rows.first
    assert_equal :register, rows.first.class.relation.name
  end

  def test_rows_of_a_derived_relation_come_from_the_model
    assert_equal [{ id: :reg_mouse_y }, { id: :reg_tv_mode }], model.rows(:wide).map(&:to_h)
  end

  def test_rows_with_a_pattern_are_those_whose_columns_equal_its_values
    assert_equal %i[reg_mouse_y reg_tv_mode], model.rows(:register, device: :iob).map(&:id)
    assert_equal %i[reg_tv_mode], model.rows(:register, device: :iob, note: "tv").map(&:id)
    assert_empty model.rows(:register, device: :tape).to_a
  end

  def test_a_pattern_value_of_another_base_type_raises_program_error
    [model, database].each do |source|
      %i[rows fetch find].each do |read|
        error = assert_raises(Strata::ProgramError) { source.public_send(read, :register, width: "16") }
        assert_equal "column width of register is integer, not string", error.message
      end
      error = assert_raises(Strata::ProgramError) { source.find(:register, device: "iob") }
      assert_equal "column device of register is symbol, not string", error.message
    end
  end

  def test_a_pattern_value_outside_its_columns_interval_or_domain_matches_no_row
    assert_empty model.rows(:register, width: 1000).to_a
    assert_empty model.rows(:register, device: :tape).to_a
  end

  def test_a_pattern_reads_the_same_rows_whatever_the_order_of_its_columns
    assert_equal %i[reg_mouse_y reg_tv_mode], model.rows(:register, width: 16, device: :iob).map(&:id)
    assert_equal %i[reg_mouse_y reg_tv_mode], model.rows(:register, device: :iob, width: 16).map(&:id)
    assert_equal %i[reg_status], model.rows(:register, width: 8).map(&:id)
  end

  # A pattern's string is copied as a row's is (R56), so a String
  # subclass's own hash and eql? decide nothing.
  def test_a_pattern_string_is_matched_by_its_characters
    lying = Class.new(String) do
      def hash = 0
      def eql?(_) = false
      def ==(_) = false
    end
    assert_equal :reg_tv_mode, model.fetch(:register, note: lying.new("tv")).id
  end

  def test_fetch_returns_the_one_matching_row
    row = model.fetch(:register, id: :reg_tv_mode)
    assert_equal 0x10, row.address
    assert_equal({ id: :reg_tv_mode, device: :iob, address: 0x10, width: 16, note: "tv" }, row.to_h)
  end

  def test_fetch_of_no_row_raises_row_error_with_the_relation_and_pattern
    error = assert_raises(Strata::RowError) { model.fetch(:register, id: :reg_nope) }
    assert_equal :register, error.relation
    assert_equal({ id: :reg_nope }, error.pattern)
    assert_equal "register holds no row for id: :reg_nope", error.message
  end

  def test_fetch_of_several_rows_raises_row_error_naming_their_number
    error = assert_raises(Strata::RowError) { model.fetch(:register, device: :iob) }
    assert_equal "register holds 2 rows for device: :iob", error.message
  end

  def test_fetch_prints_integers_in_their_columns_base
    error = assert_raises(Strata::RowError) { model.fetch(:register, address: 0xBEEF) }
    assert_equal "register holds no row for address: 0xbeef", error.message
  end

  def test_fetch_with_no_pattern_wants_a_relation_of_one_row
    error = assert_raises(Strata::RowError) { model.fetch(:wide) }
    assert_equal "wide holds 2 rows", error.message
  end

  def test_find_returns_the_one_matching_row_or_nil_when_absent
    assert_equal :reg_status, model.find(:register, device: :disk).id
    assert_nil model.find(:register, id: :reg_nope)
  end

  def test_find_of_several_rows_raises_row_error
    error = assert_raises(Strata::RowError) { model.find(:register, device: :iob) }
    assert_equal({ device: :iob }, error.pattern)
    assert_equal "register holds 2 rows for device: :iob", error.message
  end

  def test_an_unknown_relation_raises_program_error
    %i[rows fetch find].each do |read|
      error = assert_raises(Strata::ProgramError) { model.public_send(read, :nope) }
      assert_equal "no relation :nope is declared", error.message
    end
    assert_raises(Strata::ProgramError) { model.program[:nope] }
  end

  def test_an_unknown_column_raises_program_error
    error = assert_raises(Strata::ProgramError) { model.rows(:register, colour: :red) }
    assert_equal "register has no column :colour", error.message
  end

  def test_a_pattern_value_that_is_no_strata_value_raises_value_error
    [nil, 1.5, 2**64, :Upper, "\x00", "a".b].each do |value|
      error = assert_raises(Strata::ValueError) { model.find(:register, note: value) }
      assert value.equal?(error.value), "carries #{value.inspect}"
    end
  end

  def test_a_database_reads_the_rows_it_states_without_evaluating
    db = database
    assert_equal :reg_status, db.fetch(:register, width: 8).id
    assert_nil db.find(:register, id: :reg_nope)
  end

  def test_a_database_reads_each_restated_row_once
    db = Strata.program(text: RULES).database(text: [FACTS, FACTS])
    assert_equal 3, db.rows(:register).count
    assert_equal :reg_tv_mode, db.fetch(:register, note: "tv").id
  end

  def test_a_database_refuses_a_relation_a_rule_derives
    error = assert_raises(Strata::RowError) { database.fetch(:wide, id: :reg_tv_mode) }
    assert_equal :wide, error.relation
    assert_equal({ id: :reg_tv_mode }, error.pattern)
    assert_equal "wide is derived by rules; read it from a model", error.message
  end

  def test_a_database_refuses_a_derived_relation_the_rules_source_also_states
    program = Strata.program(text: "relation a(x: integer).\na(x: 1).\na(x: 2) if a(x: 1).\n")
    assert_raises(Strata::RowError) { program.database.fetch(:a, x: 1) }
  end

  def test_a_database_reads_a_relation_only_the_rules_source_states
    assert_equal %i[disk iob], database.rows(:device).map(&:name)
  end

  def test_a_database_orders_misfit_values_integer_then_symbol_then_string
    program = Strata.program(text: "relation r(v: integer).\n")
    db = program.database(text: "r(v: \"z\").\nr(v: :m).\nr(v: 3).\n")
    assert_equal [3, :m, "z"], db.rows(:r).map(&:v)
  end

  def test_a_limit_that_is_not_a_positive_integer_raises_value_error
    error = assert_raises(Strata::ValueError) { Strata::Limits.new(rows: 0) }
    assert_equal 0, error.value
    assert_raises(Strata::ValueError) { Strata::Limits.new(steps: 1.5) }
    secret = Struct.new(:token).new("hunter2")
    error = assert_raises(Strata::ValueError) { Strata::Limits.new(rows: secret) }
    refute_match(/hunter2/, error.message)
  end

  # string, hex and oct spell their text with Ruby methods that answer in
  # US-ASCII; a derived row's encoding must not depend on which rule
  # derived its value first.
  def test_strings_the_conversions_compute_are_utf8
    rules = <<~'DL'
      relation n(v: integer, id: symbol).
      relation t(s: string).
      n(v: 255, id: :ff).
      t(s: string(id)) if n(id:).
      t(s: hex(v, 0)) if n(v:).
      t(s: oct(v, 4)) if n(v:).
      t(s: string(v)) if n(v:).
    DL
    texts = Strata.program(text: rules).database.check!.rows(:t).map(&:s)
    assert_equal [["0377", Encoding::UTF_8], ["255", Encoding::UTF_8], ["ff", Encoding::UTF_8]],
                 texts.map { [_1, _1.encoding] }
  end
end
