# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Spec cases for LANGUAGE.md section 18, edits from text (R64), and for
# what it changes in the rules of statements, locations and finding
# order (R22, R23, R51, R52).

require_relative "case"

module StrataSpec
  TEXT_EDITS_CASES = [
    Case.new(
      rule: :R64, title: "an edit from text adds the row its fact states",
      rules: "relation r(x: integer).\n",
      facts: ["r(x: 1).\n"],
      edits: [[:with, { text: "r(x: 2).\n" }]],
      expect: { rows: { r: [{ x: 1 }, { x: 2 }] } }
    ),
    Case.new(
      rule: :R64, title: "an edit from text adds a block's head and its inner facts",
      rules: "relation p(id: symbol).\nrelation q(p: symbol, n: integer).\n",
      edits: [[:with, { text: <<~'FACTS' }]],
        p(id: :a) {
          q(n: 1).
          q(n: 2).
        }
      FACTS
      expect: { rows: { p: [{ id: :a }], q: [{ p: :a, n: 1 }, { p: :a, n: 2 }] } }
    ),
    Case.new(
      rule: :R64, title: "an edit from text adds a row of a relation the rules source states",
      rules: "relation r(x: integer).\nr(x: 1).\n",
      edits: [[:with, { text: "r(x: 2).\n" }]],
      expect: { rows: { r: [{ x: 1 }, { x: 2 }] } }
    ),
    Case.new(
      rule: :R64, title: "an edit from text adds a row of a relation a rule derives",
      rules: "relation a(x: integer).\nrelation d(x: integer).\na(x: 1).\nd(x:) if a(x:).\n",
      edits: [[:with, { text: "d(x: 5).\n" }]],
      expect: { rows: { d: [{ x: 1 }, { x: 5 }] } }
    ),
    Case.new(
      rule: :R64, title: "an edit from a list of texts with one name for all adds the rows of each",
      rules: "relation r(x: integer).\n",
      edits: [[:with, { text: ["r(x: 3).\n", "r(x: 2).\n"], name: "added" }]],
      expect: { rows: { r: [{ x: 2 }, { x: 3 }] } }
    ),
    Case.new(
      rule: :R64, title: "an edit from a list of texts with a name for each adds the rows of each",
      rules: "relation r(x: integer).\n",
      edits: [[:with, { text: ["r(x: 3).\n", "r(x: 2).\n"], name: ["a.facts", "b.facts"] }]],
      expect: { rows: { r: [{ x: 2 }, { x: 3 }] } }
    ),
    Case.new(
      rule: :R64, title: "an edit from a text that states no row changes nothing",
      rules: "relation r(x: integer).\n",
      facts: ["r(x: 1).\n"],
      edits: [[:with, { text: "\n" }]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R64, title: "an edit from text restating a row of the rules source raises at the fact",
      rules: "relation r(x: integer).\nr(x: 1).\n",
      edits: [[:with, { text: "r(x: 2).\nr(x: 1).\n" }]],
      expect: { error: :RowError, stage: :edit, at: [2, 1] }
    ),
    Case.new(
      rule: :R64, title: "an edit from text restating a row of a facts source raises at the fact",
      rules: "relation r(x: integer).\n",
      facts: ["r(x: 1).\n"],
      edits: [[:with, { text: "\n  r(x: 1).\n" }]],
      expect: { error: :RowError, stage: :edit, at: [2, 3] }
    ),
    Case.new(
      rule: :R64, title: "an edit from text restating a row of an earlier edit raises at the fact",
      rules: "relation r(x: integer).\n",
      edits: [[:with, [:r, { x: 2 }]], [:with, { text: "r(x: 2).\n" }]],
      expect: { error: :RowError, stage: :edit, at: [1, 1] }
    ),
    Case.new(
      rule: :R64, title: "a row two facts of one edit's text state raises at the second fact",
      rules: "relation r(x: integer).\n",
      edits: [[:with, { text: "r(x: 3).\nr(x: 4).\nr(x: 3).\n" }]],
      expect: { error: :RowError, stage: :edit, at: [3, 1] }
    ),
    Case.new(
      rule: :R64, title: "a row two texts of one edit state raises at the fact of the second",
      rules: "relation r(x: integer).\n",
      edits: [[:with, { text: ["r(x: 3).\n", "\nr(x: 3).\n"] }]],
      expect: { error: :RowError, stage: :edit, at: [2, 1] }
    ),
    Case.new(
      rule: :R64, title: "with given rows and text is a value error",
      rules: "relation r(x: integer).\n",
      edits: [[:with, [:r, { x: 2 }], { text: "r(x: 3).\n" }]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R64, title: "with given a name and no text is a value error",
      rules: "relation r(x: integer).\n",
      edits: [[:with, { name: "added" }]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R64, title: "a row an edit from text added is removed by without given the row",
      rules: "relation r(x: integer).\n",
      facts: ["r(x: 1).\n"],
      edits: [[:with, { text: "r(x: 2).\n" }], [:without, [:r, { x: 2 }]]],
      expect: { rows: { r: [{ x: 1 }] } }
    ),

    Case.new(
      rule: :R51, title: "a misfit of a row an edit reads from text sits at its fact",
      rules: "relation r(x: 0..9).\n",
      edits: [[:with, { text: "r(x: 1).\n\n   r(x: 12).\n" }]],
      expect: { findings: [{ misfit: [:r, { x: 12 }], column: :x, at: [3, 4] }] }
    ),
    Case.new(
      rule: :R51, title: "a misfit of an inner fact an edit reads from text sits at its relation name",
      rules: "relation p(id: symbol).\nrelation q(p: symbol, n: 0..9).\n",
      edits: [[:with, { text: "p(id: :a) {\n  q(n: 1).\n  q(n: 10).\n}\n" }]],
      expect: { findings: [{ misfit: [:q, { p: :a, n: 10 }], column: :n, at: [3, 3] }] }
    ),
    Case.new(
      # x without its colon is a name, not the column token x: (R4).
      rule: :R51, title: "a parse error in an edit's text sits at the first token that does not fit",
      rules: "relation r(x: integer).\n",
      edits: [[:with, { text: "r(x: 1).\n  r(x 2).\n" }]],
      expect: { error: :ParseError, stage: :edit, at: [2, 5] }
    ),
    Case.new(
      rule: :R51, title: "a program error in an edit's text sits at the fact",
      rules: "relation r(x: integer).\n",
      edits: [[:with, { text: "r(x: 1).\n  s(x: 1).\n" }]],
      expect: { error: :ProgramError, stage: :edit, at: [2, 3] }
    ),
    Case.new(
      rule: :R51, title: "a parse error in an edit's text wins over an earlier program error",
      rules: "relation r(x: integer).\n",
      edits: [[:with, { text: "s(x: 1).\nr(x 2).\n" }]],
      expect: { error: :ParseError, stage: :edit, at: [2, 3] }
    ),

    Case.new(
      rule: :R51, title: "a parse error in a later text of an edit wins over a program error in an earlier one",
      rules: "relation r(x: integer).\n",
      edits: [[:with, { text: ["s(x: 1).\n", "r(x 2).\n"] }]],
      expect: { error: :ParseError, stage: :edit, at: [1, 3] }
    ),

    Case.new(
      rule: :R52, title: "the rows of one edit's text report in text order",
      rules: "relation r(x: 0..9).\n",
      edits: [[:with, { text: "r(x: 20).\nr(x: 10).\n" }]],
      expect: { findings: [{ misfit: [:r, { x: 20 }], column: :x }, { misfit: [:r, { x: 10 }], column: :x }] }
    ),
    Case.new(
      rule: :R52, title: "a facts source, an edit by rows and an edit from text report in that order",
      rules: "relation r(x: 0..9).\n",
      facts: ["r(x: 30).\n"],
      edits: [[:with, [:r, { x: 20 }]], [:with, { text: "r(x: 10).\n" }]],
      expect: { findings: [{ misfit: [:r, { x: 30 }], column: :x }, { misfit: [:r, { x: 20 }], column: :x },
                           { misfit: [:r, { x: 10 }], column: :x }] }
    ),
    Case.new(
      rule: :R52, title: "the texts of one edit report in the order given",
      rules: "relation r(x: 0..9).\n",
      edits: [[:with, { text: ["r(x: 20).\n", "r(x: 10).\n"] }]],
      expect: { findings: [{ misfit: [:r, { x: 20 }], column: :x }, { misfit: [:r, { x: 10 }], column: :x }] }
    ),

    Case.new(
      rule: :R22, title: "edits by rows and from text leave the statement order of the sources",
      rules: "relation r(x: integer).\nr(x: 1).\n",
      facts: ["r(x: 1).\n"],
      edits: [[:with, [:r, { x: 2 }]], [:with, { text: "r(x: 3).\n" }]],
      expect: { findings: [{ restated: [:r, { x: 1 }], first: [2, 1], at: [1, 1] }] }
    ),
    Case.new(
      rule: :R23, title: "a row an edit reads from text and a rule derives sits at its fact",
      rules: "relation a(x: integer).\nrelation d(x: 0..9).\na(x: 12).\nd(x:) if a(x:).\n",
      edits: [[:with, { text: "\n d(x: 12).\n" }]],
      expect: { findings: [{ misfit: [:d, { x: 12 }], column: :x, at: [2, 2] }] }
    )
  ].freeze
end
