# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

require_relative "errors"
require_relative "syntax"
require_relative "findings"
require_relative "value"

module Strata
  # Reading rows (docs/design.md section 5.3), shared by a model and a
  # database. Each gives, in ordered(relation, pattern), the relation's
  # rows as arrays of values in R11's order, built once and kept; the
  # pattern is there only for a refusal to carry. A pattern maps
  # column names to values; a row matches when each of those columns
  # equals its value, and values of different base types are never equal
  # (R10): a pattern value of the wrong base type matches no row of a
  # model, only a misfit row a database states (R20). A read scans the
  # relation's rows; nothing indexes them by a pattern's columns.
  module Reading
    # The rows of a relation that match the pattern, as row Data, in R11's
    # order.
    def rows(name, **pattern)
      relation, matched = matching(name, pattern)
      matched.map { row(relation, _1) }.each
    end

    # The one row of a relation that matches the pattern; raises RowError
    # when no row or several do.
    def fetch(name, **pattern)
      relation, matched = matching(name, pattern)
      raise row_error(relation, pattern, matched.size) unless matched.size == 1

      row(relation, matched.first)
    end

    # The one row of a relation that matches the pattern, or nil when none
    # does; raises RowError when several do.
    def find(name, **pattern)
      relation, matched = matching(name, pattern)
      raise row_error(relation, pattern, matched.size) if matched.size > 1

      matched.first&.then { row(relation, _1) }
    end

    private

    # The relation of a name and the value arrays of its rows that match
    # the pattern. An unknown relation or column raises ProgramError and a
    # pattern value that is no Strata value ValueError, before any row is
    # read.
    def matching(name, pattern)
      relation = program[name]
      tests = pattern.map { |column, value| [column_index(relation, column), Value.check(value)] }
      [relation, ordered(relation, pattern).select { |values| tests.all? { |index, value| values[index] == value } }]
    end

    def column_index(relation, column) =
      relation.column_names.index(column) ||
      raise(ProgramError, "#{relation.name} has no column #{column.inspect}")

    def row(relation, values) = relation.row.new(**relation.column_names.zip(values).to_h)

    # "register holds 2 rows for device: :iob", the integers in their
    # columns' bases (R61).
    def row_error(relation, pattern, count)
      held = count.zero? ? "no row" : "#{count} rows"
      given = pattern.map do |column, value|
        "#{column}: #{Syntax.literal(value, Finding.base(relation.find_column(column)))}"
      end
      text = "#{relation.name} holds #{held}"
      text = "#{text} for #{given.join(', ')}" unless given.empty?
      RowError.new(text, relation: relation.name, pattern:)
    end
  end
end
