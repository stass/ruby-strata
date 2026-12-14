# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# The shape of a Strata spec case (LANGUAGE.md, "Testing").
# The cases_*.rb files beside this one each define a frozen array of cases
# named <SECTION>_CASES in StrataSpec; their expectations are written by
# hand from the reference and name no engine class.
#
# A case:
#
#   rule:    the reference rule it tests, a Symbol such as :R12
#   title:   what the case shows, unique across the suite
#   rules:   the text of the program's one rules source, or the texts of
#            its rules sources, in order, each named "(text)"
#   facts:   the texts of the database's facts sources, in order; none
#            when the error is expected at :program, which reads none
#   edits:   applied in order to the database before checking:
#              [:with, row, ...], [:without, row, ...], [:replace, old, new]
#            and an edit from text (R64), its keywords in a last Hash:
#              [:with, { text: String or [String, ...],
#                        name: String or [String, ...] }]
#            name: optional; a case expecting the ValueError of R64 may
#            give rows before the Hash, or name: without text:
#   query:   { text: String, bindings: Hash } run on the model, or nil
#   limits:  { rows: Integer, steps: Integer } given to the check
#   expect:  exactly one outcome, with its optional extras:
#              rows:     { relation => [row hash, ...] }  check! succeeds
#                        and these relations hold exactly these rows, in
#                        order
#              findings: [finding, ...]  the complete, ordered list
#                skipped:   [name, ...]  default []
#                printable: true         every finding's to_s is ASCII
#              error:    error class name, a Symbol such as :ParseError
#                stage:     required: :program, :database, :edit, :check
#                           or :query (check! for :check)
#                at:        [line, column] of the error, when asserted
#              answers:  [answer hash, ...]  the query's answers, in order
#              dump:     { relation: Symbol, text: String }  what
#                        Strata.dump writes for the model's rows of it
#
# A row is [relation, { column => value }]. A finding is a Hash whose first
# key is its kind, holding the kind's main member:
#
#   { violation: label, bindings: {...}, rows: [row, ...] }
#   { misfit: row, column: Symbol }
#   { dangling: row, columns: [Symbol, ...], target: Symbol }
#   { duplicate: relation, key: {...}, rows: [row, ...] }
#   { missing: relation, key: {...} }
#   { restated: row, first: [line, column] }
#   { failure: operation, operands: [...] }
#
# Any finding may add at: [line, column], its location, and last
# source: Integer, the position of its source in one sequence counted
# from 0 in R22's statement order (the rules sources, then the facts
# sources, then the edits, each text of an edit from text its own); a case
# asserts a location only where the rule under test is about one. Hash order is
# significant in bindings, keys and answers (the reference fixes it), so a
# runner compares them with to_a.

module StrataSpec
  OUTCOMES = %i[rows findings error answers dump].freeze
  EXTRAS = { rows: [], findings: %i[skipped printable], error: %i[stage at],
             answers: [], dump: [] }.freeze
  KINDS = { violation: %i[bindings rows], misfit: %i[column],
            dangling: %i[columns target], duplicate: %i[key rows], missing: %i[key],
            restated: %i[first], failure: %i[operands] }.freeze
  ERRORS = %i[SourceError ParseError ProgramError ValueError RowError
              Rejected LimitError].freeze
  STAGES = %i[program database edit check query].freeze
  EDITS = %i[with without replace].freeze

  Case = Data.define(:rule, :title, :rules, :facts, :edits, :query, :limits, :expect) do
    def initialize(rule:, title:, rules:, expect:, facts: [], edits: [], query: nil, limits: {}) =
      super
  end
end
