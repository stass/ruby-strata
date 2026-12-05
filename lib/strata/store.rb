# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

require_relative "errors"

module Strata
  # The counters of one check against its Limits (R60). Every stored row
  # and index key spends cells, every candidate row an atom examines and
  # every 64 bytes a text function reads or writes spends a step; crossing
  # either limit raises LimitError, which ends the check.
  class Budget
    STRING_CELL = 1024

    def initialize(limits)
      @limits = limits
      @cells = 0
      @steps = 0
    end

    def step(count = 1)
      @steps += count
      raise LimitError, "the check takes more than #{@limits.steps} steps" if @steps > @limits.steps
    end

    def cells(count)
      @cells += count
      raise LimitError, "the check stores more than #{@limits.cells} cells" if @cells > @limits.cells
    end

    # Hashing values (a lookup key, a derived row): Ruby hashes a string
    # anew each time, so one step more for every full 1,024 bytes of the
    # strings among them.
    def hashing(values) = step(values.sum { _1.is_a?(String) ? _1.bytesize : 0 } / STRING_CELL)

    # A stored row: one cell, and one more for every full 1,024 bytes of
    # the string values it holds.
    def row(values) = cells(1 + (values.sum { _1.is_a?(String) ? _1.bytesize : 0 } / STRING_CELL))
  end

  # One relation's rows during a check: an append-only list, so a row's
  # position (its id) never changes and what a round added is a range of
  # ids (relic specs/design-storage.md, "the append-only invariant"); a
  # Hash from row to id for membership; and an index per looked-up column
  # set, built at its first lookup, from the key (those columns' values) to
  # the ascending ids of the rows holding it. A row is a frozen Array of
  # values in column order.
  #
  # delta_start splits the rows into the views of relic
  # specs/design-eval.md ("the semi-naive fixed point"): old is
  # [0, delta_start), delta is [delta_start, size) and all is [0, size).
  # The evaluator inserts only between rounds, so size is fixed while a
  # round runs.
  class Table
    NONE = [].freeze

    attr_reader :relation, :rows
    attr_accessor :delta_start

    def initialize(relation, budget)
      @relation = relation
      @budget = budget
      @rows = []
      @ids = {}
      @indexes = {}
      @delta_start = 0
    end

    def size = @rows.size
    def include?(values) = @ids.key?(values)
    def id(values) = @ids[values]

    # Adds a row the caller has counted (Budget#row); false when it is
    # already held.
    def add(values)
      return false if @ids.key?(values)

      id = @rows.size
      @ids[values] = id
      @rows << values
      @indexes.each { |positions, index| file(index, positions, values, id) }
      true
    end

    # The ascending ids of the rows whose columns at positions (ascending)
    # hold key.
    def lookup(positions, key) = (@indexes[positions] ||= index(positions)).fetch(key, NONE)

    # Each row whose id is in lo...hi, among ids (ascending) or all rows.
    def each_in(lo, hi, ids = nil, &)
      if ids.nil? then (lo...hi).each { yield @rows[_1] }
      else
        start = lo.zero? ? 0 : ids.bsearch_index { _1 >= lo } || ids.size
        ids[start..].each { |id| id < hi ? yield(@rows[id]) : break }
      end
    end

    private

    def index(positions)
      @rows.each_with_index.with_object({}) { |(values, id), index| file(index, positions, values, id) }
    end

    def file(index, positions, values, id)
      key = values.values_at(*positions)
      @budget.hashing(key)
      ids = index[key] ||= begin
        @budget.cells(1)
        []
      end
      ids << id
    end
  end
end
