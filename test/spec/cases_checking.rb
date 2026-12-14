# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Spec cases for LANGUAGE.md sections 10 to 16: constraints, checking and
# findings, edits, queries, limits, printing and known values.

require_relative "case"

module StrataSpec
  REG = <<~'DL'
    relation reg(id: symbol, width: integer).
    relation io(reg: symbol).
    reg(id: :a, width: 16).
    reg(id: :b, width: 4).
    reg(id: :c, width: 32).
    reg(id: :d, width: 16).
    io(reg: :c).
  DL

  CHECKING_CASES = [
    Case.new(
      rule: :R47, title: "two constraints under one label each report their own violations",
      rules: <<~'DL',
        relation task(id: symbol, owner: symbol, team: symbol).
        relation person(name: symbol).
        relation team(name: symbol).
        person(name: :ann).
        team(name: :core).
        task(id: :t1, owner: :ann, team: :ops).
        task(id: :t2, owner: :bob, team: :core).
        forbid task_owned if task(id:, owner:), not person(name: owner).
        forbid task_owned if task(id:, team:), not team(name: team).
      DL
      expect: { findings: [
        { violation: :task_owned, bindings: { id: :t2, owner: :bob },
          rows: [[:task, { id: :t2, owner: :bob, team: :core }]], at: [8, 1] },
        { violation: :task_owned, bindings: { id: :t1, team: :ops },
          rows: [[:task, { id: :t1, owner: :ann, team: :ops }]], at: [9, 1] }
      ] }
    ),
    Case.new(
      rule: :R47, title: "of two constraints under one label only the one whose body holds reports",
      rules: "relation a(x: integer).\na(x: 1).\nforbid f if a(x: 2).\nforbid f if a(x:), x > 0.\n",
      expect: { findings: [{ violation: :f, bindings: { x: 1 }, rows: [[:a, { x: 1 }]], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R52, title: "one label in two unnamed rules texts gives a finding from each, in source order",
      rules: ["forbid f if 1 = 1.\n", "forbid f if 1 = 1.\n"],
      expect: { findings: [
        { violation: :f, bindings: {}, rows: [], at: [1, 1], source: 0 },
        { violation: :f, bindings: {}, rows: [], at: [1, 1], source: 1 }
      ] }
    ),
    Case.new(
      rule: :R50, title: "a label is skipped when one of its constraints is, and the other still reports",
      rules: <<~'DL',
        relation a(x: 0..9).
        relation b(x: integer).
        a(x: 12).
        b(x: 1).
        forbid f if a(x:).
        forbid f if b(x:).
      DL
      expect: { findings: [{ misfit: [:a, { x: 12 }], column: :x, at: [3, 1] },
                           { violation: :f, bindings: { x: 1 }, rows: [[:b, { x: 1 }]], at: [6, 1] }],
                skipped: %i[f] }
    ),
    Case.new(
      rule: :R50, title: "a label whose constraints are all skipped is listed once",
      rules: "relation a(x: 0..9).\na(x: 12).\nforbid f if a(x:).\nforbid f if a(x:), x > 1.\n",
      expect: { findings: [{ misfit: [:a, { x: 12 }], column: :x, at: [2, 1] }], skipped: %i[f] }
    ),
    Case.new(
      rule: :R47, title: "a label that names a relation is a program error",
      rules: "relation a(x: integer).\nforbid a if a(x: 1).\n",
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R47, title: "a reserved word is no label",
      rules: "relation a(x: integer).\nforbid not if a(x: 1).\n",
      expect: { error: :ParseError, stage: :program }
    ),

    Case.new(
      rule: :R48, title: "a violation keeps its bindings and the least matching rows",
      rules: <<~'DL',
        relation reg(id: symbol, addr: integer, width: integer).
        relation cite(fact: symbol, line: integer).
        reg(id: :a, addr: 4, width: 0).
        reg(id: :b, addr: 8, width: 16).
        cite(fact: :a, line: 20).
        cite(fact: :a, line: 10).
        forbid zero_width if reg(id:, width: 0), cite(fact: id).
      DL
      expect: { findings: [
        { violation: :zero_width, bindings: { id: :a },
          rows: [[:reg, { id: :a, addr: 4, width: 0 }], [:cite, { fact: :a, line: 10 }]],
          at: [7, 1] }
      ] }
    ),
    Case.new(
      rule: :R48, title: "violations order by their bindings in order of first appearance",
      rules: <<~'DL',
        relation r(k: symbol, v: integer).
        r(k: :b, v: 3).
        r(k: :a, v: 5).
        r(k: :c, v: 1).
        forbid big if r(v:, k:), d = v * 2, d > 4.
      DL
      expect: { findings: [
        { violation: :big, bindings: { v: 3, k: :b, d: 6 }, rows: [[:r, { k: :b, v: 3 }]] },
        { violation: :big, bindings: { v: 5, k: :a, d: 10 }, rows: [[:r, { k: :a, v: 5 }]] }
      ] }
    ),
    Case.new(
      rule: :R48, title: "a body without positive atoms has no rows",
      rules: "relation r(x: integer).\nforbid empty if n = count { r() }, n < 1.\n",
      expect: { findings: [{ violation: :empty, bindings: { n: 0 }, rows: [], at: [2, 1] }] }
    ),

    Case.new(
      rule: :R49, title: "independent parts of a program are all checked",
      rules: <<~'DL',
        relation a(x: 0..1).
        relation b(x: integer).
        a(x: 3).
        b(x: 1).
        forbid odd if b(x:), x mod 2 = 1.
      DL
      expect: { findings: [
        { misfit: [:a, { x: 3 }], column: :x, at: [3, 1] },
        { violation: :odd, bindings: { x: 1 }, rows: [[:b, { x: 1 }]], at: [5, 1] }
      ] }
    ),

    Case.new(
      rule: :R50, title: "a finding in one relation of a node makes the whole node unclean",
      rules: <<~'DL',
        relation a(x: integer, y: integer).
        relation b(x: integer).
        relation c(x: integer).
        a(x: :s, y: 1).
        b(x: y) if a(x: 1, y:).
        a(x:, y: 2) if b(x:).
        c(x:) if b(x:).
      DL
      expect: { findings: [{ misfit: [:a, { x: :s, y: 1 }], column: :x, at: [4, 1] }], skipped: %i[c] }
    ),
    Case.new(
      rule: :R50, title: "what reads an unclean node is skipped, the rest is checked",
      rules: <<~'DL',
        relation a(x: 0..9).
        relation b(x: integer).
        relation c(x: integer).
        relation other(x: integer).
        a(x: 12).
        other(x: 1).
        b(x:) if a(x:).
        c(x:) if b(x:).
        forbid via_b if b(x:), x > 100.
        forbid on_other if other(x:), x > 0.
      DL
      expect: {
        findings: [
          { misfit: [:a, { x: 12 }], column: :x, at: [5, 1] },
          { violation: :on_other, bindings: { x: 1 }, rows: [[:other, { x: 1 }]], at: [10, 1] }
        ],
        skipped: %i[b c via_b]
      }
    ),
    Case.new(
      rule: :R50, title: "a restated row makes its relation unclean",
      rules: <<~'DL',
        relation a(x: integer).
        relation b(x: integer).
        a(x: 1).
        a(x: 1).
        b(x:) if a(x:).
      DL
      expect: { findings: [{ restated: [:a, { x: 1 }], first: [3, 1], at: [4, 1] }], skipped: %i[b] }
    ),
    Case.new(
      rule: :R50, title: "a skipped relation reports its restated rows and nothing else",
      rules: <<~'DL',
        relation a(x: 0..1).
        relation b(x: integer).
        a(x: 5).
        b(x: 7).
        b(x: 7).
        b(x: :s).
        b(x:) if a(x:).
      DL
      expect: {
        findings: [
          { misfit: [:a, { x: 5 }], column: :x, at: [3, 1] },
          { restated: [:b, { x: 7 }], first: [4, 1], at: [5, 1] }
        ],
        skipped: %i[b]
      }
    ),
    Case.new(
      rule: :R50, title: "a failed node skips its readers",
      rules: <<~'DL',
        relation p(n: integer, d: integer).
        relation q(n: integer, r: integer).
        relation s(n: integer).
        p(n: 6, d: 0).
        q(n:, r: n / d) if p(n:, d:).
        s(n:) if q(n:).
      DL
      expect: { findings: [{ failure: :/, operands: [6, 0], at: [5, 1] }], skipped: %i[s] }
    ),
    Case.new(
      rule: :R50, title: "a relation typed by an unclean domain is skipped",
      rules: <<~'DL',
        relation dev(name: symbol, n: 0..1).
        relation reg(dev: dev).
        dev(name: :a, n: 5).
        reg(dev: :zz).
      DL
      expect: { findings: [{ misfit: [:dev, { name: :a, n: 5 }], column: :n, at: [3, 1] }],
                skipped: %i[reg] }
    ),

    Case.new(
      rule: :R51, title: "findings sit at the declaration, the inner fact and the forbid keyword",
      rules: <<~'DL',
          relation r(k: symbol, v: integer) lone per k.
        relation e(id: symbol).
        relation n(e: e, v: 0..3).
        r(k: :a, v: 1).
        r(k: :a, v: 2).
        e(id: :x) {
            n(v: 9).
        }
          forbid named if e(id: :x).
      DL
      expect: { findings: [
        { duplicate: :r, key: { k: :a }, rows: [[:r, { k: :a, v: 1 }], [:r, { k: :a, v: 2 }]],
          at: [1, 3] },
        { misfit: [:n, { e: :x, v: 9 }], column: :v, at: [7, 5] },
        { violation: :named, bindings: {}, rows: [[:e, { id: :x }]], at: [9, 3] }
      ] }
    ),
    Case.new(
      rule: :R51, title: "a derived misfit sits at the first rule that derives it",
      rules: <<~'DL',
        relation a(x: integer).
        relation b(x: 0..5).
        a(x: 7).
        b(x:) if a(x:), x > 6.
        b(x:) if a(x:).
      DL
      expect: { findings: [{ misfit: [:b, { x: 7 }], column: :x, at: [4, 1] }] }
    ),
    Case.new(
      rule: :R51, title: "a misfit row both stated and derived sits at its statement",
      rules: <<~'DL',
        relation a(x: integer).
        relation b(x: 0..5).
        a(x: 7).
        b(x:) if a(x:).
        b(x: 7).
      DL
      expect: { findings: [{ misfit: [:b, { x: 7 }], column: :x, at: [5, 1] }] }
    ),

    Case.new(
      rule: :R52, title: "findings at one place order by kind, clause and key",
      rules: <<~'DL',
        relation d(name: symbol).
        relation f(d: d, o: integer, n: string) one per d, lone per (d, o).
        d(name: :p). d(name: :q). d(name: :r).
        f(d: :p, o: 1, n: "x").
        f(d: :p, o: 1, n: "y").
        f(d: :r, o: 2, n: "z").
        f(d: :r, o: 3, n: "w").
      DL
      expect: { findings: [
        { duplicate: :f, key: { d: :p },
          rows: [[:f, { d: :p, o: 1, n: "x" }], [:f, { d: :p, o: 1, n: "y" }]], at: [2, 1] },
        { duplicate: :f, key: { d: :r },
          rows: [[:f, { d: :r, o: 2, n: "z" }], [:f, { d: :r, o: 3, n: "w" }]], at: [2, 1] },
        { duplicate: :f, key: { d: :p, o: 1 },
          rows: [[:f, { d: :p, o: 1, n: "x" }], [:f, { d: :p, o: 1, n: "y" }]], at: [2, 1] },
        { missing: :f, key: { d: :q }, at: [2, 1] }
      ] }
    ),
    Case.new(
      rule: :R52, title: "a misfit precedes a dangling value of the same row",
      rules: <<~'DL',
        relation d(name: symbol).
        relation g(d: d, w: 0..3).
        g(d: :nope, w: 7).
      DL
      expect: { findings: [
        { misfit: [:g, { d: :nope, w: 7 }], column: :w, at: [3, 1] },
        { dangling: [:g, { d: :nope, w: 7 }], columns: [:d], target: :d, at: [3, 1] }
      ] }
    ),
    Case.new(
      rule: :R52, title: "a row dangling from two domains orders by row, then by its references' first columns",
      rules: <<~'DL',
        relation a(name: symbol).
        relation b(name: symbol).
        relation s(y: symbol, x: symbol).
        relation u(y: b, x: a).
        s(y: :q, x: :p).
        s(y: :p, x: :q).
        u(y:, x:) if s(y:, x:).
      DL
      expect: { findings: [
        { dangling: [:u, { y: :p, x: :q }], columns: [:y], target: :b, at: [7, 1] },
        { dangling: [:u, { y: :p, x: :q }], columns: [:x], target: :a, at: [7, 1] },
        { dangling: [:u, { y: :q, x: :p }], columns: [:y], target: :b, at: [7, 1] },
        { dangling: [:u, { y: :q, x: :p }], columns: [:x], target: :a, at: [7, 1] }
      ] }
    ),
    Case.new(
      rule: :R52, title: "a rules source's findings precede a facts source's",
      rules: "relation a(x: 0..1).\nrelation b(x: 0..1).\n\n\na(x: 4).\n",
      facts: ["b(x: 4).\n"],
      expect: { findings: [
        { misfit: [:a, { x: 4 }], column: :x, at: [5, 1] },
        { misfit: [:b, { x: 4 }], column: :x, at: [1, 1] }
      ] }
    ),

    Case.new(
      rule: :R53, title: "a finding's text escapes control and non-ASCII bytes",
      rules: "relation a(x: string, n: 0..1).\na(x: \"\t\u00e9\", n: 5).\n",
      expect: { findings: [{ misfit: [:a, { x: "\t\u00e9", n: 5 }], column: :n, at: [2, 1] }],
                printable: true }
    ),
    Case.new(
      rule: :R54, title: "check! on a database with findings raises Rejected",
      rules: "relation a(x: 0..1).\na(x: 2).\n",
      expect: { error: :Rejected, stage: :check }
    ),
    Case.new(
      rule: :R54, title: "a model holds stated and derived rows and empty relations",
      rules: <<~'DL',
        relation a(x: integer).
        relation b(x: integer).
        relation e(x: integer).
        a(x: 1).
        b(x: x + 1) if a(x:).
      DL
      expect: { rows: { a: [{ x: 1 }], b: [{ x: 2 }], e: [] } }
    ),

    Case.new(
      rule: :R55, title: "with adds a row",
      rules: "relation r(x: integer) lone.\n",
      facts: ["r(x: 1).\n"],
      edits: [[:with, [:r, { x: 2 }]]],
      expect: { findings: [{ duplicate: :r, key: {}, rows: [[:r, { x: 1 }], [:r, { x: 2 }]] }] }
    ),
    Case.new(
      rule: :R55, title: "without removes a row",
      rules: "relation r(x: integer) one.\n",
      facts: ["r(x: 1).\n"],
      edits: [[:without, [:r, { x: 1 }]]],
      expect: { findings: [{ missing: :r, key: {} }] }
    ),
    Case.new(
      rule: :R55, title: "without removes every statement of a row",
      rules: "relation r(x: integer).\n",
      facts: ["r(x: 1).\nr(x: 1).\n"],
      edits: [[:without, [:r, { x: 1 }]]],
      expect: { rows: { r: [] } }
    ),
    Case.new(
      rule: :R55, title: "replace swaps one row for another",
      rules: "relation r(x: 0..9).\n",
      facts: ["r(x: 1).\n"],
      edits: [[:replace, [:r, { x: 1 }], [:r, { x: 12 }]]],
      expect: { findings: [{ misfit: [:r, { x: 12 }], column: :x }] }
    ),
    Case.new(
      rule: :R55, title: "with of a row already stated is refused",
      rules: "relation r(x: integer).\n",
      facts: ["r(x: 1).\n"],
      edits: [[:with, [:r, { x: 1 }]]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R55, title: "with of one row twice in a call is refused",
      rules: "relation r(x: integer).\n",
      edits: [[:with, [:r, { x: 2 }], [:r, { x: 2 }]]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R55, title: "without of a row not stated is refused",
      rules: "relation r(x: integer).\n",
      facts: ["r(x: 1).\n"],
      edits: [[:without, [:r, { x: 2 }]]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R55, title: "replace of a row by itself is refused",
      rules: "relation r(x: integer).\n",
      facts: ["r(x: 1).\n"],
      edits: [[:replace, [:r, { x: 1 }], [:r, { x: 1 }]]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R55, title: "without of one row twice in a call is refused",
      rules: "relation r(x: integer).\n",
      facts: ["r(x: 1).\n"],
      edits: [[:without, [:r, { x: 1 }], [:r, { x: 1 }]]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R55, title: "replace by a row already stated is refused",
      rules: "relation r(x: integer).\n",
      facts: ["r(x: 1).\nr(x: 2).\n"],
      edits: [[:replace, [:r, { x: 1 }], [:r, { x: 2 }]]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R55, title: "without removes a row an earlier edit added",
      rules: "relation r(x: integer).\n",
      facts: ["r(x: 1).\n"],
      edits: [[:with, [:r, { x: 2 }]], [:without, [:r, { x: 2 }]]],
      expect: { rows: { r: [{ x: 1 }] } }
    ),
    Case.new(
      rule: :R52, title: "a row added by an edit sorts after every source",
      rules: "relation r(x: 0..9).\n",
      facts: ["r(x: 20).\n"],
      edits: [[:with, [:r, { x: 10 }]]],
      expect: { findings: [{ misfit: [:r, { x: 20 }], column: :x }, { misfit: [:r, { x: 10 }], column: :x }] }
    ),
    Case.new(
      rule: :R52, title: "rows added by edits sort edit by edit",
      rules: "relation r(x: 0..9).\n",
      edits: [[:with, [:r, { x: 12 }]], [:with, [:r, { x: 11 }]]],
      expect: { findings: [{ misfit: [:r, { x: 12 }], column: :x }, { misfit: [:r, { x: 11 }], column: :x }] }
    ),
    Case.new(
      rule: :R52, title: "rows of one edit sort by row",
      rules: "relation r(x: 0..9).\n",
      edits: [[:with, [:r, { x: 12 }], [:r, { x: 11 }]]],
      expect: { findings: [{ misfit: [:r, { x: 11 }], column: :x }, { misfit: [:r, { x: 12 }], column: :x }] }
    ),
    Case.new(
      rule: :R52, title: "misfits of equal rows in two relations at one edit order by relation name",
      rules: "relation b(x: 0..9).\nrelation a(x: 0..9).\n",
      edits: [[:with, [:b, { x: 10 }], [:a, { x: 10 }]]],
      expect: { findings: [{ misfit: [:a, { x: 10 }], column: :x }, { misfit: [:b, { x: 10 }], column: :x }] }
    ),
    Case.new(
      rule: :R52, title: "misfits of rows in two relations at one edit order by relation name, then by row",
      rules: "relation b(x: 0..9).\nrelation a(x: 0..9).\n",
      edits: [[:with, [:b, { x: 11 }], [:a, { x: :z }], [:b, { x: 10 }]]],
      expect: { findings: [
        { misfit: [:a, { x: :z }], column: :x },
        { misfit: [:b, { x: 10 }], column: :x },
        { misfit: [:b, { x: 11 }], column: :x }
      ] }
    ),
    Case.new(
      rule: :R52, title: "dangling equal rows in two relations at one edit order by relation name",
      rules: "relation d(n: symbol).\nrelation b(x: d).\nrelation a(x: d).\n",
      edits: [[:with, [:b, { x: :z }], [:a, { x: :z }]]],
      expect: { findings: [
        { dangling: [:a, { x: :z }], columns: [:x], target: :d },
        { dangling: [:b, { x: :z }], columns: [:x], target: :d }
      ] }
    ),

    Case.new(
      rule: :R56, title: "nil is no value",
      rules: "relation r(x: integer).\n",
      edits: [[:with, [:r, { x: nil }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "a float is no value",
      rules: "relation r(x: integer).\n",
      edits: [[:with, [:r, { x: 1.5 }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "an integer of 2^64 is no value",
      rules: "relation r(x: integer).\n",
      edits: [[:with, [:r, { x: 2**64 }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "a symbol the language cannot spell is no value",
      rules: "relation r(x: symbol).\n",
      edits: [[:with, [:r, { x: :"has-own" }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "a symbol starting with a digit is no value",
      rules: "relation r(x: symbol).\n",
      edits: [[:with, [:r, { x: :"9a" }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "a symbol starting with an underscore is no value",
      rules: "relation r(x: symbol).\n",
      edits: [[:with, [:r, { x: :_a }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "a mixed-case symbol from Ruby is a value",
      rules: "relation r(x: symbol).\n",
      edits: [[:with, [:r, { x: :hasOwnProperty }], [:r, { x: :Has }]]],
      expect: { rows: { r: [{ x: :Has }, { x: :hasOwnProperty }] } }
    ),
    Case.new(
      rule: :R56, title: "a mixed-case symbol from Ruby is checked against a domain",
      rules: <<~'DL',
        relation member(name: symbol).
        relation use(m: member).
        member(name: :hasOwnProperty).
      DL
      edits: [[:with, [:use, { m: :hasOwnProperty }], [:use, { m: :HasOwnProperty }]]],
      expect: { findings: [{ dangling: [:use, { m: :HasOwnProperty }], columns: [:m], target: :member }] }
    ),
    Case.new(
      rule: :R56, title: "a mixed-case symbol binds a query variable",
      rules: "relation r(x: symbol, n: integer).\nr(x: :valueOf, n: 1).\nr(x: :valueof, n: 2).\n",
      query: { text: "r(x:, n:)", bindings: { x: :valueOf } },
      expect: { answers: [{ n: 1 }] }
    ),
    Case.new(
      rule: :R56, title: "a string that is not UTF-8 is no value",
      rules: "relation r(x: string).\n",
      edits: [[:with, [:r, { x: "\xFF" }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "a string in another encoding is no value",
      rules: "relation r(x: string).\n",
      edits: [[:with, [:r, { x: "\u00e9".b }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "a string holding a control character is no value",
      rules: "relation r(x: string).\n",
      edits: [[:with, [:r, { x: "\e[2J" }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "a string holding NUL is no value",
      rules: "relation r(x: string).\n",
      edits: [[:with, [:r, { x: "a\0b" }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "a string holding line feed, tab and carriage return is a value",
      rules: "relation r(x: string).\n",
      edits: [[:with, [:r, { x: "a\nb\tc\r" }]]],
      expect: { rows: { r: [{ x: "a\nb\tc\r" }] } }
    ),
    Case.new(
      rule: :R56, title: "a US-ASCII string is a value",
      rules: "relation r(x: string).\n",
      edits: [[:with, [:r, { x: 16.to_s }]]],
      expect: { rows: { r: [{ x: "16" }] } }
    ),
    Case.new(
      rule: :R56, title: "a string over 65,536 bytes is no value",
      rules: "relation r(x: string).\n",
      edits: [[:with, [:r, { x: "y" * 65_537 }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "a row missing a column is refused",
      rules: "relation r(x: integer, y: integer).\n",
      edits: [[:with, [:r, { x: 1 }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "a row naming an unknown column is refused",
      rules: "relation r(x: integer).\n",
      edits: [[:with, [:r, { x: 1, y: 2 }]]],
      expect: { error: :ValueError, stage: :edit }
    ),
    Case.new(
      rule: :R56, title: "a value of the wrong base type is accepted and misfits",
      rules: "relation r(x: integer).\n",
      edits: [[:with, [:r, { x: :sym }]]],
      expect: { findings: [{ misfit: [:r, { x: :sym }], column: :x }] }
    ),

    Case.new(
      rule: :R57, title: "with takes a row of a relation a rules source states",
      rules: "relation k(x: symbol).\nk(x: :a).\n",
      edits: [[:with, [:k, { x: :b }]]],
      expect: { rows: { k: [{ x: :a }, { x: :b }] } }
    ),
    Case.new(
      rule: :R57, title: "with takes a row of a derived relation, and what reads it sees the row",
      rules: <<~'DL',
        relation a(x: integer).
        relation b(x: integer).
        relation c(x: integer).
        a(x: 1).
        b(x:) if a(x:).
        c(x:) if b(x:).
      DL
      edits: [[:with, [:b, { x: 2 }]]],
      expect: { rows: { b: [{ x: 1 }, { x: 2 }], c: [{ x: 1 }, { x: 2 }] } }
    ),
    Case.new(
      rule: :R57, title: "with takes a row a rule derives and nothing states",
      rules: "relation a(x: integer).\nrelation b(x: integer).\na(x: 1).\nb(x:) if a(x:).\n",
      edits: [[:with, [:b, { x: 1 }]]],
      expect: { rows: { b: [{ x: 1 }] } }
    ),
    Case.new(
      rule: :R57, title: "a row a rule derives, added by with, is stated and can be added only once",
      rules: "relation a(x: integer).\nrelation b(x: integer).\na(x: 1).\nb(x:) if a(x:).\n",
      edits: [[:with, [:b, { x: 1 }]], [:with, [:b, { x: 1 }]]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R57, title: "a row a rule derives, added by with and removed by without, stays derived",
      rules: "relation a(x: integer).\nrelation b(x: integer).\na(x: 1).\nb(x:) if a(x:).\n",
      edits: [[:with, [:b, { x: 1 }]], [:without, [:b, { x: 1 }]]],
      expect: { rows: { b: [{ x: 1 }] } }
    ),
    Case.new(
      rule: :R57, title: "with of a row a rules source states is refused as already stated",
      rules: "relation k(x: symbol).\nk(x: :a).\n",
      edits: [[:with, [:k, { x: :a }]]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R57, title: "without of a row a rules source states is refused",
      rules: "relation k(x: symbol).\nk(x: :a).\nk(x: :b).\n",
      edits: [[:without, [:k, { x: :a }]]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R57, title: "replace of a row a rules source states is refused",
      rules: "relation k(x: symbol).\nk(x: :a).\n",
      edits: [[:replace, [:k, { x: :a }], [:k, { x: :b }]]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R57, title: "without of a row a rules source and a facts source both state is refused",
      rules: "relation k(x: symbol).\nk(x: :a).\n",
      facts: ["k(x: :a).\n"],
      edits: [[:without, [:k, { x: :a }]]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R57, title: "without removes a row an edit added to a relation a rules source states",
      rules: "relation k(x: symbol).\nk(x: :a).\n",
      edits: [[:with, [:k, { x: :b }]], [:without, [:k, { x: :b }]]],
      expect: { rows: { k: [{ x: :a }] } }
    ),
    Case.new(
      rule: :R57, title: "without removes a row a facts source states of a relation a rules source states",
      rules: "relation k(x: symbol).\nk(x: :a).\n",
      facts: ["k(x: :b).\n"],
      edits: [[:without, [:k, { x: :b }]]],
      expect: { rows: { k: [{ x: :a }] } }
    ),
    Case.new(
      rule: :R57, title: "replace exchanges a row an edit added to a derived relation",
      rules: "relation a(x: integer).\nrelation b(x: integer).\na(x: 1).\nb(x:) if a(x:).\n",
      edits: [[:with, [:b, { x: 2 }]], [:replace, [:b, { x: 2 }], [:b, { x: 3 }]]],
      expect: { rows: { b: [{ x: 1 }, { x: 3 }] } }
    ),
    Case.new(
      rule: :R57, title: "without of a row a rule derives and nothing states is refused",
      rules: "relation a(x: integer).\nrelation b(x: integer).\na(x: 1).\nb(x:) if a(x:).\n",
      edits: [[:without, [:b, { x: 1 }]]],
      expect: { error: :RowError, stage: :edit }
    ),
    Case.new(
      rule: :R57, title: "a row added to a relation a rules source states reaches a negated atom",
      rules: <<~'DL',
        relation u(x: symbol).
        relation k(x: symbol).
        relation v(x: symbol).
        u(x: :a).
        u(x: :b).
        k(x: :a).
        v(x:) if u(x:), not k(x:).
      DL
      edits: [[:with, [:k, { x: :b }]]],
      expect: { rows: { v: [] } }
    ),
    Case.new(
      rule: :R57, title: "a row added to a derived relation reaches an aggregate",
      rules: <<~'DL',
        relation a(x: integer).
        relation b(x: integer).
        relation n(c: integer).
        a(x: 1).
        b(x:) if a(x:).
        n(c:) if a(x: 1), c = count { b(x: y), y > 0 }.
      DL
      edits: [[:with, [:b, { x: 2 }]]],
      expect: { rows: { n: [{ c: 2 }] } }
    ),
    Case.new(
      rule: :R57, title: "a row added to a domain a rules source states admits a value",
      rules: "relation k(x: symbol).\nrelation e(x: k).\nk(x: :a).\ne(x: :a).\n",
      edits: [[:with, [:e, { x: :b }]], [:with, [:k, { x: :b }]]],
      expect: { rows: { e: [{ x: :a }, { x: :b }] } }
    ),
    Case.new(
      rule: :R57, title: "a value added to a domain a rules source states keeps a rules row from dangling",
      rules: "relation k(x: symbol).\nrelation e(x: k).\nk(x: :a).\ne(x: :b).\n",
      edits: [[:with, [:k, { x: :b }]]],
      expect: { findings: [] }
    ),
    Case.new(
      rule: :R57, title: "a facts value removed from a domain a rules source states leaves a rules row dangling",
      rules: "relation k(x: symbol).\nrelation e(x: k).\nk(x: :a).\ne(x: :b).\n",
      facts: ["k(x: :b).\n"],
      edits: [[:without, [:k, { x: :b }]]],
      expect: { findings: [{ dangling: [:e, { x: :b }], columns: [:x], target: :k }] }
    ),

    Case.new(
      rule: :R58, title: "a query binds keywords and answers its other variables in order",
      rules: REG,
      query: { text: "reg(id:, width: w), w > min, not io(reg: id)", bindings: { min: 8 } },
      expect: { answers: [{ id: :a, w: 16 }, { id: :d, w: 16 }] }
    ),
    Case.new(
      rule: :R58, title: "a query's answers are distinct",
      rules: REG,
      query: { text: "reg(width: w)", bindings: {} },
      expect: { answers: [{ w: 4 }, { w: 16 }, { w: 32 }] }
    ),
    Case.new(
      rule: :R58, title: "a keyword-bound variable on the left of an equality compares",
      rules: REG,
      query: { text: "reg(id:, width: w), x = w", bindings: { x: 16 } },
      expect: { answers: [{ id: :a, w: 16 }, { id: :d, w: 16 }] }
    ),
    Case.new(
      rule: :R58, title: "a failing binding gives no answer",
      rules: REG,
      query: { text: "reg(width: w), q = 64 / (w - 16)", bindings: {} },
      expect: { answers: [{ w: 4, q: -5 }, { w: 32, q: 4 }] }
    ),
    Case.new(
      rule: :R58, title: "a keyword naming no variable is a program error",
      rules: REG,
      query: { text: "reg(width: w)", bindings: { min: 8 } },
      expect: { error: :ProgramError, stage: :query }
    ),
    Case.new(
      rule: :R58, title: "a keyword of the wrong base type is a program error",
      rules: REG,
      query: { text: "reg(width: w), w > min", bindings: { min: :eight } },
      expect: { error: :ProgramError, stage: :query }
    ),
    Case.new(
      rule: :R58, title: "a keyword that is no value is a value error",
      rules: REG,
      query: { text: "reg(width: w), w > min", bindings: { min: 1.5 } },
      expect: { error: :ValueError, stage: :query }
    ),
    Case.new(
      rule: :R58, title: "a query outside the grammar is a parse error",
      rules: REG,
      query: { text: "reg(width: w) if", bindings: {} },
      expect: { error: :ParseError, stage: :query }
    ),
    Case.new(
      rule: :R58, title: "a query's members come in order of first appearance, its answers ordered by them",
      rules: REG,
      query: { text: "reg(width: w, id: i)", bindings: {} },
      expect: { answers: [{ w: 4, i: :b }, { w: 16, i: :a }, { w: 16, i: :d }, { w: 32, i: :c }] }
    ),
    Case.new(
      rule: :R58, title: "a query without answer variables answers once when it holds",
      rules: REG,
      query: { text: "reg(id: x, width: 16), not io(reg: x)", bindings: { x: :a } },
      expect: { answers: [{}] }
    ),
    Case.new(
      rule: :R58, title: "a query without answer variables has no answer when it fails to hold",
      rules: REG,
      query: { text: "reg(id: :c), not io(reg: :c)", bindings: {} },
      expect: { answers: [] }
    ),
    Case.new(
      rule: :R58, title: "an aggregate's result is an answer and its braces' variables are not",
      rules: REG,
      query: { text: "n = count { reg(id:) }", bindings: {} },
      expect: { answers: [{ n: 4 }] }
    ),
    Case.new(
      rule: :R58, title: "a keyword naming a variable inside braces binds it as a shared variable",
      rules: REG,
      query: { text: "n = count { reg(id:, width: w) }", bindings: { w: 16 } },
      expect: { answers: [{ n: 2 }] }
    ),
    Case.new(
      rule: :R58, title: "an answer variable named as R14 refuses a column is a program error",
      rules: REG,
      query: { text: "reg(id: hash)", bindings: {} },
      expect: { error: :ProgramError, stage: :query, at: [1, 1] }
    ),
    Case.new(
      rule: :R46, title: "a query checks its keyword values before it is parsed",
      rules: REG,
      query: { text: "reg(", bindings: { min: 1.5 } },
      expect: { error: :ValueError, stage: :query }
    ),

    Case.new(
      rule: :R59, title: "a body of 256 literals is accepted",
      rules: "relation a(x: integer).\nforbid big if #{(['a(x: 1)'] * 256).join(', ')}.\n",
      expect: { rows: { a: [] } }
    ),
    Case.new(
      rule: :R59, title: "a body of 257 literals is a limit error",
      rules: "relation a(x: integer).\nforbid big if #{(['a(x: 1)'] * 257).join(', ')}.\n",
      expect: { error: :LimitError, stage: :program }
    ),
    Case.new(
      rule: :R59, title: "an expression of depth 32 is accepted",
      rules: "relation s(x: integer).\nrelation a(x: integer).\ns(x: 0).\n" \
             "a(x: y#{' + 1' * 31}) if s(x: y).\n",
      expect: { rows: { a: [{ x: 31 }] } }
    ),
    Case.new(
      rule: :R59, title: "an expression of depth 33 is a limit error",
      rules: "relation s(x: integer).\nrelation a(x: integer).\ns(x: 0).\n" \
             "a(x: y#{' + 1' * 32}) if s(x: y).\n",
      expect: { error: :LimitError, stage: :program }
    ),

    Case.new(
      rule: :R59, title: "parentheses count toward depth: 31 pairs are accepted",
      rules: "relation s(x: integer).\ns(x: 0).\n" \
             "forbid f if s(x: y), y = #{'(' * 31}1#{')' * 31}.\n",
      expect: { rows: { s: [{ x: 0 }] } }
    ),
    Case.new(
      rule: :R59, title: "parentheses count toward depth: 32 pairs are a limit error",
      rules: "relation s(x: integer).\ns(x: 0).\n" \
             "forbid f if s(x: y), y = #{'(' * 32}1#{')' * 32}.\n",
      expect: { error: :LimitError, stage: :program }
    ),
    Case.new(
      rule: :R59, title: "a declaration of 256 columns is accepted",
      rules: "relation w(#{(1..256).map { "c#{_1}: integer" }.join(', ')}).\n",
      expect: { rows: { w: [] } }
    ),
    Case.new(
      rule: :R59, title: "a declaration of 257 columns is a limit error",
      rules: "relation w(#{(1..257).map { "c#{_1}: integer" }.join(', ')}).\n",
      expect: { error: :LimitError, stage: :program }
    ),
    Case.new(
      rule: :R59, title: "a parse error after a declaration of too many columns wins",
      rules: "relation w(#{(1..257).map { "c#{_1}: integer" }.join(', ')}).\nw(c1: 1 1).\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R60, title: "a rule deriving more rows than the rows limit is a limit error at the rule",
      rules: "relation n(a: integer).\nn(a: 0).\nn(a: b) if n(a:), b = a + 1.\n",
      limits: { rows: 100 },
      expect: { error: :LimitError, stage: :check, at: [3, 1] }
    ),
    Case.new(
      rule: :R60, title: "stated rows do not count toward the rows limit",
      rules: "relation a(x: integer).\n#{(1..5).map { "a(x: #{_1}).\n" }.join}",
      limits: { rows: 1 },
      expect: { rows: { a: (1..5).map { { x: _1 } } } }
    ),
    Case.new(
      rule: :R60, title: "more satisfying bindings than the step limit is a limit error at the constraint",
      rules: "relation a(x: integer).\nrelation b(y: integer).\n" \
             "#{(1..40).map { "a(x: #{_1}).\nb(y: #{_1}).\n" }.join}" \
             "forbid pair if a(x:), b(y:).\n",
      limits: { steps: 1000 },
      expect: { error: :LimitError, stage: :check, at: [83, 1] }
    ),
    Case.new(
      rule: :R60, title: "a join that keeps nothing still counts its candidate rows",
      rules: "relation a(x: integer).\nrelation b(y: integer).\n" \
             "#{(1..40).map { "a(x: #{_1}).\nb(y: #{_1}).\n" }.join}" \
             "forbid far if a(x:), b(y:), y > x + 1000.\n",
      limits: { steps: 1000 },
      expect: { error: :LimitError, stage: :check, at: [83, 1] }
    ),
    Case.new(
      rule: :R60, title: "a rule joining more candidate rows than the step limit is a limit error at the rule",
      rules: "relation a(x: integer).\nrelation p(x: integer, y: integer).\n" \
             "#{(1..40).map { "a(x: #{_1}).\n" }.join}" \
             "p(x:, y:) if a(x:), a(x: y).\n",
      limits: { steps: 1000 },
      expect: { error: :LimitError, stage: :check, at: [43, 1] }
    ),

    Case.new(
      rule: :R60, title: "a query past the step limit of its model's check is a limit error at the query",
      rules: REG,
      query: { text: "reg(id:, width: w), w > 8", bindings: {} },
      limits: { steps: 3 },
      expect: { error: :LimitError, stage: :query, at: [1, 1] }
    ),

    Case.new(
      rule: :R60, title: "an aggregate's braces count their candidates once per combination of shared values",
      rules: "relation a(x: integer).\nrelation c(z: integer).\n" \
             "#{(1..40).map { "a(x: #{_1}).\nc(z: #{_1}).\n" }.join}" \
             "forbid wide if a(x:), n = count { c(z:), z > x }, n > 100.\n",
      limits: { steps: 1000 },
      expect: { error: :LimitError, stage: :check, at: [83, 1] }
    ),
    Case.new(
      rule: :R61, title: "dump writes each integer in its interval's base",
      rules: <<~'DL',
        relation base(a: 0o0..0o777).
        relation reg(id: symbol, addr: 0o0..0o77777777, mask: 0x0..0xFFFF, bits: 0b0..0b1111,
                     n: -9..9, s: string, b: base, w: integer).
        base(a: 0o17).
        reg(id: :r, addr: 0o764104, mask: 0xBEEF, bits: 0b101, n: -3, s: "q\"\\", b: 15, w: 0x10).
      DL
      expect: { dump: { relation: :reg,
                        text: 'reg(id: :r, addr: 0o764104, mask: 0xbeef, bits: 0b101, ' \
                              'n: -3, s: "q\"\\\\", b: 0o17, w: 16).' + "\n" } }
    ),
    Case.new(
      rule: :R61, title: "dump writes negative values, escapes and rows in order",
      rules: <<~'DL',
        relation v(k: symbol, x: -0o10..0o10, t: string).
        v(k: :b, x: 7, t: "tab\tend").
        v(k: :a, x: -8, t: "line\nfeed\r").
      DL
      expect: { dump: { relation: :v,
                        text: 'v(k: :a, x: -0o10, t: "line\nfeed\r").' + "\n" \
                              'v(k: :b, x: 0o7, t: "tab\tend").' + "\n" } }
    ),
    Case.new(
      rule: :R61, title: "dump writes a mixed-case symbol as it is",
      rules: <<~'DL',
        relation m(name: symbol, n: integer).
        m(name: :hasOwnProperty, n: 1).
        m(name: :Has, n: 2).
      DL
      expect: { dump: { relation: :m,
                        text: "m(name: :Has, n: 2).\nm(name: :hasOwnProperty, n: 1).\n" } }
    ),
    Case.new(
      rule: :R61, title: "a dump of mixed-case symbols reads back as its rows",
      rules: "relation m(name: symbol, n: integer).\n",
      facts: ["m(name: :Has, n: 2).\nm(name: :hasOwnProperty, n: 1).\n"],
      expect: { rows: { m: [{ name: :Has, n: 2 }, { name: :hasOwnProperty, n: 1 }] } }
    ),

    Case.new(
      rule: :R62, title: "a constant of a closed domain that the rules sources do not state is a program error",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        relation flagged(id: symbol).
        kind(k: :leaf).
        kind(k: :node).
        item(id: :a, kind: :leaf).
        flagged(id:) if item(id:, kind: :lef).
      DL
      expect: { error: :ProgramError, stage: :program, at: [7, 1] }
    ),
    Case.new(
      rule: :R62, title: "an unknown constant of a closed domain in a negated atom is a program error",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        relation flagged(id: symbol).
        kind(k: :leaf).
        item(id: :a, kind: :leaf).
        flagged(id:) if item(id:), not item(id:, kind: :node).
      DL
      expect: { error: :ProgramError, stage: :program, at: [6, 1] }
    ),
    Case.new(
      rule: :R62, title: "an unknown constant of a closed domain inside aggregate braces is a program error",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        relation total(n: integer).
        kind(k: :leaf).
        item(id: :a, kind: :leaf).
        total(n:) if n = count { item(kind: :node) }.
      DL
      expect: { error: :ProgramError, stage: :program, at: [6, 1] }
    ),
    Case.new(
      rule: :R62, title: "an unknown constant of a closed domain in a head is a program error",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        relation seed(id: symbol).
        kind(k: :leaf).
        seed(id: :a).
        item(id:, kind: :node) if seed(id:).
      DL
      expect: { error: :ProgramError, stage: :program, at: [6, 1] }
    ),
    Case.new(
      rule: :R62, title: "an unknown constant of a closed domain compared by = after a variable is a program error",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        kind(k: :leaf).
        item(id: :a, kind: :leaf).
        forbid nodes if item(kind: k), k = :node.
      DL
      expect: { error: :ProgramError, stage: :program, at: [5, 1] }
    ),
    Case.new(
      rule: :R62, title: "an unknown constant of a closed domain compared by = before a variable is a program error",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        kind(k: :leaf).
        item(id: :a, kind: :leaf).
        forbid nodes if item(kind: k), :node = k.
      DL
      expect: { error: :ProgramError, stage: :program, at: [5, 1] }
    ),
    Case.new(
      rule: :R62, title: "an unknown constant of a closed domain compared by != after a variable is a program error",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        kind(k: :leaf).
        item(id: :a, kind: :leaf).
        forbid other if item(kind: k), k != :node.
      DL
      expect: { error: :ProgramError, stage: :program, at: [5, 1] }
    ),
    Case.new(
      rule: :R62, title: "an unknown constant of a closed domain compared by != before a variable is a program error",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        kind(k: :leaf).
        item(id: :a, kind: :leaf).
        forbid other if item(kind: k), :node != k.
      DL
      expect: { error: :ProgramError, stage: :program, at: [5, 1] }
    ),
    Case.new(
      rule: :R62, title: "an unknown constant of a closed domain compared inside braces is a program error",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        kind(k: :leaf).
        item(id: :a, kind: :leaf).
        forbid none if n = count { item(kind: k), k = :node }, n = 0.
      DL
      expect: { error: :ProgramError, stage: :program, at: [5, 1] }
    ),
    Case.new(
      rule: :R62, title: "known constants of a closed domain are accepted wherever they stand",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        relation leaf(id: symbol).
        relation tagged(id: symbol, kind: kind).
        relation total(n: integer).
        kind(k: :leaf).
        kind(k: :node).
        item(id: :a, kind: :leaf).
        item(id: :b, kind: :node).
        leaf(id:) if item(id:, kind: :leaf), not item(id:, kind: :node).
        leaf(id:) if item(id:, kind: k), k = :leaf, :node != k.
        tagged(id:, kind: :node) if leaf(id:).
        total(n:) if n = count { item(kind: :node) }.
        forbid nodeless if total(n: 0).
      DL
      expect: { rows: { leaf: [{ id: :a }], tagged: [{ id: :a, kind: :node }], total: [{ n: 1 }] } }
    ),
    Case.new(
      rule: :R62, title: "a closed domain of integers refuses an integer its rules sources do not state",
      rules: <<~'DL',
        relation level(n: integer).
        relation task(id: symbol, level: level).
        level(n: 1).
        level(n: 2).
        task(id: :a, level: 2).
        forbid deep if task(level: 3).
      DL
      expect: { error: :ProgramError, stage: :program, at: [6, 1] }
    ),
    Case.new(
      rule: :R62, title: "a closed domain of integers accepts a stated value however it is written",
      rules: <<~'DL',
        relation level(n: integer).
        relation task(id: symbol, level: level).
        relation top(id: symbol).
        level(n: 1).
        level(n: 2).
        task(id: :a, level: 2).
        top(id:) if task(id:, level: 0b10).
      DL
      expect: { rows: { top: [{ id: :a }] } }
    ),
    Case.new(
      rule: :R62, title: "a domain stated only by inner facts of a block is closed",
      rules: <<~'DL',
        relation group(g: symbol).
        relation member(g: group, m: symbol).
        relation tag(g: member).
        group(g: :x) {
          member(m: :one).
        }
        tag(g: :x).
        forbid stray if tag(g: :y).
      DL
      expect: { error: :ProgramError, stage: :program, at: [8, 1] }
    ),
    Case.new(
      rule: :R62, title: "a domain only a facts source states is open",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        relation flagged(id: symbol).
        flagged(id:) if item(id:, kind: :node).
      DL
      facts: ["kind(k: :leaf).\nitem(id: :a, kind: :leaf).\n"],
      expect: { rows: { flagged: [] } }
    ),
    Case.new(
      rule: :R62, title: "a domain a rule derives is open, though a rules source states rows of it",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation extra(k: symbol).
        relation item(id: symbol, kind: kind).
        relation flagged(id: symbol).
        kind(k: :leaf).
        kind(k:) if extra(k:).
        item(id: :a, kind: :leaf).
        flagged(id:) if item(id:, kind: :node).
      DL
      expect: { rows: { flagged: [] } }
    ),
    Case.new(
      rule: :R62, title: "an order comparison may name a value outside a closed domain",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        relation early(id: symbol).
        kind(k: :leaf).
        kind(k: :node).
        item(id: :a, kind: :leaf).
        item(id: :b, kind: :node).
        early(id:) if item(id:, kind: k), k < :m.
      DL
      expect: { rows: { early: [{ id: :a }] } }
    ),
    Case.new(
      rule: :R62, title: "a query may name a value outside a closed domain",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        kind(k: :leaf).
        item(id: :a, kind: :leaf).
      DL
      query: { text: "item(id:, kind: :node)", bindings: {} },
      expect: { answers: [] }
    ),
    Case.new(
      rule: :R62, title: "only a column's own domain is checked, not the domain its first column leads to",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation sort(s: kind).
        relation item(id: symbol, sort: sort).
        relation flagged(id: symbol).
        kind(k: :leaf).
        flagged(id:) if item(id:, sort: :node).
      DL
      facts: ["sort(s: :leaf).\nitem(id: :a, sort: :leaf).\n"],
      expect: { rows: { flagged: [] } }
    ),
    Case.new(
      rule: :R62, title: "a column of a base type takes any constant of that type",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind, note: symbol).
        relation flagged(id: symbol).
        kind(k: :leaf).
        item(id: :a, kind: :leaf, note: :leaf).
        flagged(id:) if item(id:, note: :node).
      DL
      expect: { rows: { flagged: [] } }
    ),
    Case.new(
      rule: :R62, title: "a query may name a value a facts source adds to a closed domain",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        kind(k: :leaf).
        item(id: :a, kind: :leaf).
      DL
      facts: ["kind(k: :node).\nitem(id: :b, kind: :node).\n"],
      query: { text: "item(id:, kind: :node)", bindings: {} },
      expect: { answers: [{ id: :b }] }
    ),
    Case.new(
      rule: :R62, title: "a constant reaching a column only through an assigned variable is not checked",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation r(k: kind).
        relation h(k: symbol).
        kind(k: :leaf).
        r(k: :leaf).
        h(k:) if k = :zz, not r(k:).
      DL
      expect: { rows: { h: [{ k: :zz }] } }
    ),
    Case.new(
      rule: :R62, title: "a parenthesised constant of a closed domain is checked like the constant",
      rules: <<~'DL',
        relation kind(k: symbol).
        relation item(id: symbol, kind: kind).
        kind(k: :leaf).
        item(id: :a, kind: :leaf).
        forbid nodes if item(kind: k), k = (:node).
      DL
      expect: { error: :ProgramError, stage: :program, at: [5, 1] }
    )
  ].freeze
end
