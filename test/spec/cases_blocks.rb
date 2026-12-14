# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Spec cases for blocks guided by the parent clause and for nested blocks
# (R21), with the rules they lean on: fit (R20), restated rows (R22),
# what order changes (R46), skipping (R50), the parsing limits (R59),
# parent clauses (R63) and edits from text (R64).

require_relative "case"

module StrataSpec
  # The declarations most cases share: an item, its parts keyed within
  # it, and notes under a part, whose parent clause names two columns.
  MANUAL = <<~'DL'
    relation item(name: symbol).
    relation part(item: item, name: symbol, title: string)
        lone per (item, name), in item(item).
    relation note(item: item, part: symbol, text: string)
        in part(item, part).
  DL

  # A port under its unit, the parent named by its second column.
  PORTS = <<~'DL'
    relation unit(name: symbol).
    relation port(name: symbol, unit: unit, width: 1..64)
        lone per name, in unit(unit).
  DL

  # A relation whose inner facts take only its first column.
  CHAIN = "relation c(n: integer, m: integer).\n"

  # depth heads of c, each in the block of the one before and indented
  # by two spaces a level, the innermost block holding inner; then after.
  # The i-th head is on line i of the text, at column 2i - 1.
  def self.chain(depth, inner: "c(m: #{depth}).", after: "")
    heads = (0...depth).map { "#{'  ' * _1}#{_1.zero? ? 'c(n: 0, m: 0)' : "c(m: #{_1})"} {\n" }
    closes = (0...depth).reverse_each.map { "#{'  ' * _1}}\n" }
    "#{heads.join}#{'  ' * depth}#{inner}\n#{closes.join}#{after}"
  end

  # An item's block split into one block for each of its parts.
  SPLIT = <<~'DL'
    item(name: :manual) {
      part(name: :setup, title: "Setup") {
        note(text: "Read.").
      }
    }
    item(name: :manual) {
      part(name: :use, title: "Use") {
        note(text: "Use.").
      }
    }
  DL

  BLOCKS_CASES = [
    Case.new(
      rule: :R21, title: "an inner fact under its parent's head takes both columns its parent clause names",
      rules: MANUAL + <<~'DL',
        item(name: :manual).
        part(item: :manual, name: :setup, title: "Setup") {
          note(text: "Read the whole part first.").
        }
      DL
      expect: { rows: {
        part: [{ item: :manual, name: :setup, title: "Setup" }],
        note: [{ item: :manual, part: :setup, text: "Read the whole part first." }]
      } }
    ),
    Case.new(
      rule: :R21, title: "an inner fact takes its parent's key into the column its parent clause names, wherever it sits",
      rules: PORTS + <<~'DL',
        unit(name: :alu) {
          port(name: :a, width: 32).
          port(name: :carry, width: 1).
        }
      DL
      expect: { rows: {
        unit: [{ name: :alu }],
        port: [{ name: :a, unit: :alu, width: 32 }, { name: :carry, unit: :alu, width: 1 }]
      } }
    ),
    Case.new(
      rule: :R21, title: "blocks nest, each level taking from the head immediately enclosing it",
      rules: MANUAL + <<~'DL',
        item(name: :manual) {
          part(name: :setup, title: "Setup") {
            note(text: "Read the whole part first.").
            note(text: "Keep the old file.").
          }
          part(name: :use, title: "Use").
        }
      DL
      expect: { rows: {
        item: [{ name: :manual }],
        part: [{ item: :manual, name: :setup, title: "Setup" }, { item: :manual, name: :use, title: "Use" }],
        note: [{ item: :manual, part: :setup, text: "Keep the old file." },
               { item: :manual, part: :setup, text: "Read the whole part first." }]
      } }
    ),
    Case.new(
      rule: :R21, title: "each facts source's inner facts take from the heads of their own blocks",
      rules: PORTS,
      facts: ["unit(name: :a) {\n  port(name: :x, width: 1).\n}\n",
              "unit(name: :b) {\n  port(name: :y, width: 2).\n}\n"],
      expect: { rows: {
        unit: [{ name: :a }, { name: :b }],
        port: [{ name: :x, unit: :a, width: 1 }, { name: :y, unit: :b, width: 2 }]
      } }
    ),
    Case.new(
      rule: :R64, title: "each text of an edit takes from the heads of its own blocks",
      rules: PORTS,
      edits: [[:with, { text: ["unit(name: :a) {\n  port(name: :x, width: 1).\n}\n",
                               "unit(name: :b) {\n  port(name: :y, width: 2).\n}\n"],
                        name: %w[one two] }]],
      expect: { rows: {
        unit: [{ name: :a }, { name: :b }],
        port: [{ name: :x, unit: :a, width: 1 }, { name: :y, unit: :b, width: 2 }]
      } }
    ),

    Case.new(
      rule: :R21, title: "an inner fact under its one-column parent's head takes its first column",
      rules: MANUAL + <<~'DL',
        item(name: :manual) {
          part(name: :setup, title: "Setup").
        }
      DL
      expect: { rows: { part: [{ item: :manual, name: :setup, title: "Setup" }] } }
    ),
    Case.new(
      rule: :R21, title: "an inner fact under a head that is its first column's domain but not its parent takes its first column",
      rules: MANUAL + <<~'DL',
        item(name: :manual) {
          part(name: :setup, title: "Setup").
          note(part: :setup, text: "Read.").
        }
      DL
      expect: { rows: { note: [{ item: :manual, part: :setup, text: "Read." }] } }
    ),
    Case.new(
      rule: :R21, title: "a child under a head that is not its parent takes its first column and gives its parent's",
      rules: PORTS + <<~'DL',
        relation chip(name: symbol).
        unit(name: :alu).
        chip(name: :p) {
          port(unit: :alu, width: 3).
        }
      DL
      expect: { rows: { port: [{ name: :p, unit: :alu, width: 3 }] } }
    ),
    Case.new(
      rule: :R21, title: "three columns a parent clause names out of order are taken from the head in the clause's order",
      rules: <<~'DL',
        relation cell(row: symbol, col: symbol, sheet: symbol, color: symbol) lone per (row, col, sheet).
        relation mark(sheet: symbol, row: symbol, col: symbol, tag: symbol) in cell(row, col, sheet).
        cell(row: :r, col: :c, sheet: :s, color: :red) {
          mark(tag: :bold).
        }
      DL
      expect: { rows: { mark: [{ sheet: :s, row: :r, col: :c, tag: :bold }] } }
    ),
    Case.new(
      rule: :R21, title: "parent columns named apart from the parent's and after the child's own are taken from the head",
      rules: MANUAL + <<~'DL',
        relation step(text: string, of_item: item, of_part: symbol) in part(of_item, of_part).
        item(name: :manual).
        part(item: :manual, name: :setup, title: "Setup") {
          step(text: "Open the case.").
        }
      DL
      expect: { rows: { step: [{ text: "Open the case.", of_item: :manual, of_part: :setup }] } }
    ),
    Case.new(
      rule: :R21, title: "an inner fact giving the first column it takes from its parent is a program error at the fact",
      rules: MANUAL + <<~'DL',
        item(name: :manual).
        part(item: :manual, name: :setup, title: "Setup") {
          note(item: :manual, text: "Read.").
        }
      DL
      expect: { error: :ProgramError, stage: :program, at: [8, 3] }
    ),
    Case.new(
      rule: :R21, title: "an inner fact giving a later column it takes from its parent is a program error at the fact",
      rules: MANUAL + <<~'DL',
        item(name: :manual).
        part(item: :manual, name: :setup, title: "Setup") {
          note(text: "Read.", part: :setup).
        }
      DL
      expect: { error: :ProgramError, stage: :program, at: [8, 3] }
    ),
    Case.new(
      rule: :R21, title: "a taken value that misfits the inner fact's column is a finding at the inner fact",
      rules: <<~'DL',
        relation bank(n: integer).
        relation cell(bank: 0..3, v: integer) in bank(bank).
        bank(n: 9) {
          cell(v: 1).
        }
      DL
      expect: { findings: [{ misfit: [:cell, { bank: 9, v: 1 }], column: :bank, at: [4, 3] }] }
    ),
    Case.new(
      rule: :R21, title: "an empty nested block states its head",
      rules: MANUAL + <<~'DL',
        item(name: :manual) {
          part(name: :setup, title: "Setup") {
          }
        }
      DL
      expect: { rows: { part: [{ item: :manual, name: :setup, title: "Setup" }], note: [] } }
    ),
    Case.new(
      rule: :R21, title: "a rule inside a nested block is a parse error",
      rules: MANUAL + <<~'DL',
        item(name: :manual) {
          part(name: :setup, title: "Setup") {
            note(text: "x") if item(name: :manual).
          }
        }
      DL
      expect: { error: :ParseError, stage: :program, at: [8, 21] }
    ),
    Case.new(
      rule: :R21, title: "a declaration inside a nested block is a parse error",
      rules: MANUAL + <<~'DL',
        item(name: :manual) {
          part(name: :setup, title: "Setup") {
            relation extra(x: integer).
          }
        }
      DL
      expect: { error: :ParseError, stage: :program, at: [8, 14] }
    ),
    Case.new(
      rule: :R21, title: "a nested block in a facts source states its rows",
      rules: MANUAL,
      facts: [SPLIT.lines.values_at(0, 1, 2, 3, 6, 7, 8, 9).join],
      expect: { rows: {
        item: [{ name: :manual }],
        part: [{ item: :manual, name: :setup, title: "Setup" }, { item: :manual, name: :use, title: "Use" }],
        note: [{ item: :manual, part: :setup, text: "Read." }, { item: :manual, part: :use, text: "Use." }]
      } }
    ),
    Case.new(
      rule: :R64, title: "a nested block in an edit from text adds its rows",
      rules: MANUAL,
      edits: [[:with, { text: SPLIT.lines.values_at(0, 1, 2, 3, 6, 7, 8, 9).join }]],
      expect: { rows: {
        item: [{ name: :manual }],
        part: [{ item: :manual, name: :setup, title: "Setup" }, { item: :manual, name: :use, title: "Use" }],
        note: [{ item: :manual, part: :setup, text: "Read." }, { item: :manual, part: :use, text: "Use." }]
      } }
    ),

    Case.new(
      rule: :R22, title: "an inner fact stated twice at the third level is restated at the second",
      rules: MANUAL + <<~'DL',
        item(name: :manual) {
          part(name: :setup, title: "Setup") {
            note(text: "Read.").
            note(text: "Read.").
          }
        }
      DL
      expect: { findings: [{ restated: [:note, { item: :manual, part: :setup, text: "Read." }], first: [8, 5], at: [9, 5] }] }
    ),
    Case.new(
      rule: :R50, title: "a block split into two restates its head and skips what depends on it",
      rules: MANUAL + SPLIT,
      expect: { findings: [{ restated: [:item, { name: :manual }], first: [6, 1], at: [11, 1] }],
                skipped: %i[note part] }
    ),
    Case.new(
      rule: :R46, title: "the split block merged states the same rows with no finding",
      rules: MANUAL + SPLIT.lines.values_at(0, 1, 2, 3, 6, 7, 8, 9).join,
      expect: { rows: {
        item: [{ name: :manual }],
        part: [{ item: :manual, name: :setup, title: "Setup" }, { item: :manual, name: :use, title: "Use" }],
        note: [{ item: :manual, part: :setup, text: "Read." }, { item: :manual, part: :use, text: "Use." }]
      } }
    ),
    Case.new(
      rule: :R22, title: "a merged block stating one note in each of its former halves restates the second",
      rules: MANUAL + <<~'DL',
        item(name: :manual) {
          part(name: :setup, title: "Setup") {
            note(text: "Read.").
          }
          part(name: :use, title: "Use").
          note(part: :setup, text: "Read.").
        }
      DL
      expect: { findings: [{ restated: [:note, { item: :manual, part: :setup, text: "Read." }], first: [8, 5], at: [11, 3] }] }
    ),
    Case.new(
      rule: :R50, title: "a split block's child in its head's node is checked in full and a grandchild in another is skipped",
      rules: MANUAL + "item(name: x) if part(item: x).\n" + SPLIT.sub('title: "Use"', "title: 1"),
      expect: { findings: [
                  { restated: [:item, { name: :manual }], first: [7, 1], at: [12, 1] },
                  { misfit: [:part, { item: :manual, name: :use, title: 1 }], column: :title, at: [13, 3] }
                ],
                skipped: %i[note] }
    ),
    Case.new(
      rule: :R50, title: "two blocks of one part key with different titles are a duplicate and skip the notes",
      rules: MANUAL + <<~'DL',
        item(name: :manual).
        part(item: :manual, name: :setup, title: "A") {
          note(text: "One.").
        }
        part(item: :manual, name: :setup, title: "B") {
          note(text: "Two.").
        }
      DL
      expect: { findings: [{ duplicate: :part, key: { item: :manual, name: :setup },
                             rows: [[:part, { item: :manual, name: :setup, title: "A" }],
                                    [:part, { item: :manual, name: :setup, title: "B" }]] }],
                skipped: %i[note] }
    ),
    Case.new(
      rule: :R46, title: "sibling blocks state their rows in R11 order whatever their text order",
      rules: MANUAL + <<~'DL',
        item(name: :manual) {
          part(name: :use, title: "Use") {
            note(text: "Use.").
          }
          part(name: :setup, title: "Setup") {
            note(text: "Read.").
          }
        }
      DL
      expect: { rows: {
        part: [{ item: :manual, name: :setup, title: "Setup" }, { item: :manual, name: :use, title: "Use" }],
        note: [{ item: :manual, part: :setup, text: "Read." }, { item: :manual, part: :use, text: "Use." }]
      } }
    ),
    Case.new(
      rule: :R46, title: "sibling blocks in text order state the same rows",
      rules: MANUAL + <<~'DL',
        item(name: :manual) {
          part(name: :setup, title: "Setup") {
            note(text: "Read.").
          }
          part(name: :use, title: "Use") {
            note(text: "Use.").
          }
        }
      DL
      expect: { rows: {
        part: [{ item: :manual, name: :setup, title: "Setup" }, { item: :manual, name: :use, title: "Use" }],
        note: [{ item: :manual, part: :setup, text: "Read." }, { item: :manual, part: :use, text: "Use." }]
      } }
    ),

    Case.new(
      rule: :R59, title: "blocks nest 32 deep",
      rules: CHAIN + chain(32),
      expect: { rows: { c: (0..32).map { { n: 0, m: _1 } } } }
    ),
    Case.new(
      rule: :R59, title: "a 33rd nested block head is a limit error at its relation name",
      rules: CHAIN + chain(33),
      expect: { error: :LimitError, stage: :program, at: [34, 65] }
    ),
    Case.new(
      rule: :R46, title: "a parse error after a 33rd nested block head wins over the limit error",
      rules: CHAIN + chain(33, after: ")\n"),
      expect: { error: :ParseError, stage: :program, at: [69, 1] }
    ),
    Case.new(
      rule: :R46, title: "a parse error inside the 33rd nested block wins over the limit error",
      rules: CHAIN + chain(33, inner: "c(m: x)."),
      expect: { error: :ParseError, stage: :program, at: [35, 72] }
    ),
    Case.new(
      rule: :R46, title: "a parse error in a later source wins over a 33rd nested block head in an earlier one",
      rules: [CHAIN + chain(33), ")\n"],
      expect: { error: :ParseError, stage: :program, at: [1, 1] }
    ),
    Case.new(
      rule: :R64, title: "an edit from text nesting 33 block heads is a limit error at the 33rd",
      rules: CHAIN,
      edits: [[:with, { text: chain(33), name: "more" }]],
      expect: { error: :LimitError, stage: :edit, at: [33, 65] }
    ),
    Case.new(
      rule: :R64, title: "a parse error after 33 nested block heads in an edit from text wins over the limit error",
      rules: CHAIN,
      edits: [[:with, { text: chain(33, after: ")\n"), name: "more" }]],
      expect: { error: :ParseError, stage: :edit, at: [68, 1] }
    ),
    Case.new(
      rule: :R64, title: "an edit from text whose block head the database states is a row error at the head",
      rules: "relation entry(id: symbol).\nrelation tag(name: symbol, label: string).\nentry(id: :e).\n",
      edits: [[:with, { text: "entry(id: :e) {\n  tag(label: \"x\").\n}\n" }]],
      expect: { error: :RowError, stage: :edit, at: [1, 1] }
    ),
    Case.new(
      rule: :R22, title: "a facts source block whose head the program states restates the head and states its inner facts",
      rules: "relation entry(id: symbol).\nrelation tag(name: symbol, label: string).\nentry(id: :e).\n",
      facts: ["entry(id: :e) {\n  tag(label: \"x\").\n  tag(label: \"x\").\n}\n"],
      expect: { findings: [
        { restated: [:entry, { id: :e }], first: [3, 1], at: [1, 1], source: 1 },
        { restated: [:tag, { name: :e, label: "x" }], first: [2, 3], at: [3, 3], source: 1 }
      ] }
    )
  ].freeze
end
