# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

require_relative "errors"
require_relative "source"
require_relative "parser"
require_relative "program"
require_relative "findings"
require_relative "evaluator"
require_relative "memo"

module Strata
  # A program and the rows it states (docs/design.md section 5.1):
  # the program's own facts, then those of its facts sources (R22's
  # statement order). sources lists every source's name in that order.
  # A database keeps the result of each check it completes, one for each
  # limits value (design section 8), so checking it again, with check or
  # check!, does not evaluate again.
  class Database
    attr_reader :program, :stated, :sources

    # The database of a program and its facts sources: files, read from
    # disk, then text. Like a program, it is built stage by stage (R46):
    # every source is read, then parsed as facts (R2), then its rows are
    # checked against the declarations and R23.
    def self.build(program, files: [], text: [])
      sources = Source.numbered([*files.map { Source.from_file(_1) }, *Array(text).map { Source.from_text(_1) }],
                                first: program.sources.size)
      rows = Facts.new(program.relations).call(Parser.parse(sources, role: :facts))
      fixed = program.fixed_relations
      refused = rows.find { fixed.key?(_1.relation) }
      if refused
        raise ProgramError.new("a facts source may not state #{refused.relation}, which the rules state or derive",
                               at: refused.at)
      end
      new(program, (program.facts + rows).freeze, (program.sources + sources.map(&:name)).freeze)
    end

    def initialize(program, stated, sources)
      @program = program
      @stated = stated
      @sources = sources
      @results = Memo.new
      freeze
    end

    # Every finding and the skipped names (R49 to R52); raises only
    # LimitError.
    def check(limits: Limits.new) = result(limits).report

    # The model when the check has no findings, else raises Rejected (R54).
    def check!(limits: Limits.new)
      kept = result(limits)
      raise Rejected, kept.report.findings unless kept.model

      kept.model
    end

    private

    # A completed check: its report and, when it has no findings, its
    # model; nil otherwise.
    Result = Data.define(:report, :model)
    private_constant :Result

    def result(limits) = @results.fetch(limits) { evaluate(limits) }

    def evaluate(limits)
      report, tables = Evaluator.new(program, stated, limits:).call
      return Result.new(report:, model: nil) unless report.findings.empty?

      Result.new(report:, model: Model.new(program, tables.transform_values(&:rows).freeze))
    end
  end

  # Every relation's rows of a database without findings, in R11's order.
  class Model
    attr_reader :program

    # rows maps each relation's name to its rows in any order; a
    # relation's rows are put in order the first time they are read, and
    # kept.
    def initialize(program, rows)
      @program = program
      @rows = rows
      @sorted = Memo.new
      freeze
    end

    # The rows of a relation as row Data, in order.
    def rows(name)
      relation = program[name]
      sorted = @sorted.fetch(name) { Order.sort_rows(@rows.fetch(name)).freeze }
      sorted.map { relation.row.new(**relation.column_names.zip(_1).to_h) }.each
    end
  end
end
