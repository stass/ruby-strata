# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

require_relative "errors"
require_relative "source"
require_relative "parser"
require_relative "program"
require_relative "findings"
require_relative "evaluator"

module Strata
  # A program and the rows it states (docs/design.md section 5.1):
  # the program's own facts, then those of its facts sources (R22's
  # statement order). sources lists every source's name in that order.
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
      freeze
    end

    # Every finding and the skipped names (R49 to R52); raises only
    # LimitError.
    def check(limits: Limits.new) = evaluate(limits).first

    # The model when the check has no findings, else raises Rejected (R54).
    def check!(limits: Limits.new)
      report, tables = evaluate(limits)
      raise Rejected, report.findings unless report.findings.empty?

      Model.new(program, tables.transform_values { Order.sort_rows(_1.rows).freeze }.freeze)
    end

    private

    def evaluate(limits) = Evaluator.new(program, stated, limits:).call
  end

  # Every relation's rows of a database without findings, in R11's order.
  class Model
    attr_reader :program

    def initialize(program, rows)
      @program = program
      @rows = rows
      freeze
    end

    # The rows of a relation as row Data, in order.
    def rows(name)
      relation = program[name]
      @rows.fetch(name).map { relation.row.new(**relation.column_names.zip(_1).to_h) }.each
    end
  end
end
