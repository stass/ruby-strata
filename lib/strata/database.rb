# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

require_relative "errors"
require_relative "source"
require_relative "parser"
require_relative "fact_reader"
require_relative "program"
require_relative "findings"
require_relative "evaluator"
require_relative "memo"
require_relative "reading"
require_relative "query"

module Strata
  # A program and the rows it states (docs/design.md section 5.1):
  # the program's own facts, then those of its facts sources, then the
  # rows edits added, edit by edit (R22's statement order). sources lists
  # the name of every source; edits count after them as sources without
  # a name (R51, R52), and @edits counts the edits that made it. A
  # database keeps the result of each check it completes, one for each
  # limits value (design section 8), so checking it again, with check or
  # check!, does not evaluate again. A database an edit made keeps no
  # other database. It keeps @earlier: for each limits value, the Record
  # of an earlier check in its line of edits and the relations its edits
  # changed since. Its check reuses every node those relations do not
  # reach (design section 6.2). It reads the
  # rows it states as a model does (Reading), without evaluating
  # anything, for every relation no rule derives.
  class Database
    include Reading

    attr_reader :program, :stated, :sources

    # The database of a program and its facts sources: files, read from
    # disk, then text. Like a program, it is built stage by stage (R46):
    # every source is read, then parsed as facts (R2), then its rows are
    # checked against the declarations. A facts source may state rows of
    # any relation (R23).
    def self.build(program, files: [], text: [], name: Source::TEXT_NAME)
      sources = Source.numbered([*files.map { Source.from_file(_1) }, *Source.from_texts(text, name:)],
                                first: program.sources.size)
      statings = FactReader.read(sources) || Facts.of(Parser.parse(sources, role: :facts))
      rows = Facts.new(program.relations).call(statings)
      new(program, (program.facts + rows).freeze, (program.sources + sources.map(&:name)).freeze)
    end

    def initialize(program, stated, sources, edits: 0, earlier: {}.freeze)
      @program = program
      @stated = stated
      @sources = sources
      @edits = edits
      @earlier = earlier
      @results = Memo.new
      @sorted = Memo.new
      @indexes = Memo.new
      @statements = Memo.new
      freeze
    end

    # R55: a database that also states the rows; one that states none of
    # them, every statement of each removed; and one stating new in place
    # of old. A row an edit adds is located at the call (R51). The
    # receiver is unchanged.
    def with(*rows) = edit(call: caller_locations(1, 1).first, add: rows)
    def without(*rows) = edit(call: caller_locations(1, 1).first, remove: rows)
    def replace(old, new) = edit(call: caller_locations(1, 1).first, remove: [old], add: [new])

    # Every finding, the skipped names (R49 to R52) and what the check
    # counted (Stats); raises only LimitError.
    def check(limits: Limits.new) = result(limits).report

    # The model when the check has no findings, else raises Rejected (R54).
    def check!(limits: Limits.new)
      kept = result(limits)
      raise Rejected, kept.report.findings unless kept.model

      kept.model
    end

    private

    # A completed check: its report; when it has no findings, its model,
    # nil otherwise; and its Evaluator::Record, for a database an edit of
    # this one makes to reuse.
    Result = Data.define(:report, :model, :record)
    private_constant :Result

    def result(limits) = @results.fetch(limits) { evaluate(limits) }

    # The database an edit makes; the receiver is unchanged (R55).
    #
    # * Every row of the edit is taken through R56 again, all of them
    #   before any RowError (R46), so the database holds only values R56
    #   passed, whatever built the row.
    # * A row removed is one no rules source states (R57), is stated, and
    #   is given once.
    # * A row added, of any relation, is neither stated by the receiver
    #   nor given twice.
    #
    # replace(old, new) is one edit, its new row located at the replace
    # call. replace(old, old) adds a row the receiver states, so the check
    # of added rows refuses it (R55) unless a rules source states old,
    # when the check of removed rows refuses it first (R57). Every row an
    # edit adds is located at its call (R51), with the edit's source
    # position (R52).
    def edit(call:, remove: [], add: [])
      removing = remove.map { key(_1) }
      adding = add.map { key(_1) }
      raise RowError.new("an edit of no row changes nothing", relation: nil) if removing.empty? && adding.empty?

      gone = removing.each_with_object({}) do |key, seen|
        refuse(key, "no edit may remove a row a rules source states") if program.rules_stated.key?(key)
        refuse(key, "an edit removing a row not stated changes nothing") unless statements.key?(key)
        refuse(key, "an edit removing a row twice changes nothing more") if seen.key?(key)
        seen[key] = true
      end
      at = Location.new(file: call.path, line: call.lineno, column: 0, source: edit_source)
      added = adding.each_with_object({}) do |key, seen|
        refuse(key, "an edit adding a row already stated changes nothing") if statements.key?(key)
        refuse(key, "an edit adding a row twice changes nothing more") if seen.key?(key)
        seen[key] = Stated.new(relation: key.first, values: key.last, at:)
      end
      changed = [*removing, *adding].to_h { [_1.first, true] }.freeze
      self.class.new(program, [*unstate(stated, gone), *added.values].freeze, sources, edits: @edits + 1,
                                                                                    earlier: earlier_for(changed))
    end

    # What a database an edit of this one makes reuses, by limits value:
    # this database's own result, else the one it reuses itself, with the
    # relations changed since joined by those the edit changes.
    def earlier_for(changed)
      inherited = @earlier.transform_values { _1.with(changed: _1.changed.merge(changed).freeze) }
      own = @results.to_h.transform_values { Evaluator::Earlier.new(record: _1.record, changed:) }
      inherited.merge(own).freeze
    end

    # The key, [relation, values], of a row given to an edit; anything
    # but a row of this program's relations raises ValueError.
    def key(row)
      relation = program.relations.each_value.find { _1.row === row }
      raise ValueError.new("a #{row.class} is not a row of this program", value: row) unless relation

      [relation.name, Value.row(relation, row.to_h).values.freeze]
    end

    # Raises the RowError of a row an edit may not take: the reason, then
    # the row, so a long row cut by Error's limit leaves the reason whole.
    # The row and the pattern are built from the key's checked values, not
    # from the row the caller gave.
    def refuse(key, reason)
      row = program[key.first].row.new(**pattern(key))
      raise RowError.new("#{reason}: #{Finding.row_text(row)}", relation: key.first, pattern: pattern(key))
    end

    # A key's values by column name.
    def pattern((name, values)) = program[name].column_names.zip(values).to_h

    # Every row the database states, by key, built on the first edit.
    def statements = @statements.fetch(:keys) { stated.to_h { [_1.key, true] } }

    # The statements left when every statement of each row gone, by key,
    # is removed.
    def unstate(rows, gone) = gone.empty? ? rows : rows.reject { gone.key?(_1.key) }

    # The source position of the rows the next edit adds: after every
    # source and every earlier edit.
    def edit_source = sources.size + @edits

    # The distinct rows the database states of a relation, in R11's order.
    # A relation a rule derives has rows only a model knows.
    def ordered(relation, pattern)
      name = relation.name
      if program.derived?(name)
        raise RowError.new("#{name} is derived by rules; read it from a model", relation: name, pattern:)
      end

      @sorted.fetch(name) do
        distinct = stated.filter_map { _1.values if _1.relation == name }.uniq
        Order.sort_rows(distinct).freeze
      end
    end

    def evaluate(limits)
      report, _, record = Evaluator.new(program, stated, limits:, earlier: @earlier[limits]).call
      Result.new(report:, model: (Model.new(program, record.rows, limits:) if report.findings.empty?), record:)
    end

    attr_reader :indexes
  end

  # Every relation's rows of a database without findings, in R11's order,
  # and the limits of the check that made it, which its queries count
  # against (R60).
  class Model
    include Reading

    attr_reader :program

    # rows maps each relation's name to its rows in any order; a
    # relation's rows are put in order the first time they are read, and
    # kept.
    def initialize(program, rows, limits:)
      @program = program
      @rows = rows
      @limits = limits
      @sorted = Memo.new
      @indexes = Memo.new
      @answers = Memo.new
      freeze
    end

    # The answers of a query (R58): an Enumerator of Data, one for each
    # distinct combination of the values of the query's variables that
    # no keyword binds.
    def query(text, **bindings) = Query.answers(program, @rows, text, bindings, limits: @limits, classes: @answers)

    private

    attr_reader :indexes

    def ordered(relation, _pattern) = @sorted.fetch(relation.name) { Order.sort_rows(@rows.fetch(relation.name)).freeze }
  end
end
