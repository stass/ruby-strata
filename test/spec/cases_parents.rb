# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Spec cases for LANGUAGE.md section 17, parent clauses, and for the rules
# of other sections as they read a parent: names (R4), keys over a
# reference (R15, R17, R18), fit (R20), dependencies (R44), skipping
# (R50) and finding order (R52).

require_relative "case"

module StrataSpec
  PARENTS_CASES = [
    Case.new(
      rule: :R4, title: "in is an ordinary name outside a clause",
      rules: <<~'DL',
        relation in(in: symbol).
        relation c(in: symbol) in in(in).
        in(in: :a).
        c(in: :a).
        in(in:) if c(in:).
      DL
      expect: { rows: { in: [{ in: :a }], c: [{ in: :a }] } }
    ),

    Case.new(
      rule: :R15, title: "one per a parent's columns that are every column is a program error",
      rules: <<~'DL',
        relation p(a: symbol).
        relation c(a: symbol) in p(a), one per a.
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R15, title: "a key naming columns of no reference is refused beside a parent",
      rules: <<~'DL',
        relation p(a: symbol, b: symbol).
        relation c(a: symbol, b: symbol, v: integer) in p(a, b), some per a.
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R15, title: "a key over part of a parent's columns and another column is refused",
      rules: <<~'DL',
        relation p(a: symbol).
        relation c(a: symbol, b: symbol) in p(a), some per (a, b).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R15, title: "one per a column with a domain and a narrower parent ranges over the parent's values",
      rules: <<~'DL',
        relation d(n: symbol).
        relation p(n: d).
        relation c(x: d, v: integer) in p(x), one per x.
        d(n: :a).
        d(n: :b).
        d(n: :c).
        p(n: :a).
        p(n: :b).
        c(x: :a, v: 1).
      DL
      expect: { findings: [{ missing: :c, key: { x: :b }, at: [3, 1] }] }
    ),
    Case.new(
      rule: :R15, title: "a domain value outside a narrower parent needs no row and dangles from the parent",
      rules: <<~'DL',
        relation d(n: symbol).
        relation p(n: d).
        relation c(x: d, v: integer) in p(x), one per x.
        d(n: :a).
        d(n: :b).
        d(n: :c).
        d(n: :e).
        p(n: :a).
        p(n: :b).
        c(x: :b, v: 1).
        c(x: :c, v: 2).
      DL
      expect: { findings: [
        { missing: :c, key: { x: :a }, at: [3, 1] },
        { dangling: [:c, { x: :c, v: 2 }], columns: [:x], target: :p, at: [11, 1] }
      ] }
    ),
    Case.new(
      rule: :R15, title: "some per a column ranges over a domain narrower than the parent",
      rules: <<~'DL',
        relation d(n: symbol).
        relation p(n: symbol).
        relation c(x: d, v: integer) in p(x), some per x.
        d(n: :a).
        d(n: :b).
        p(n: :a).
        p(n: :b).
        p(n: :q).
        c(x: :a, v: 1).
      DL
      expect: { findings: [{ missing: :c, key: { x: :b }, at: [3, 1] }] }
    ),
    Case.new(
      rule: :R15, title: "a parent value outside a narrower domain needs no row and dangles from the domain",
      rules: <<~'DL',
        relation d(n: symbol).
        relation p(n: symbol).
        relation c(x: d, v: integer) in p(x), one per x.
        d(n: :a).
        d(n: :b).
        p(n: :a).
        p(n: :b).
        p(n: :q).
        p(n: :r).
        c(x: :b, v: 1).
        c(x: :q, v: 2).
      DL
      expect: { findings: [
        { missing: :c, key: { x: :a }, at: [3, 1] },
        { dangling: [:c, { x: :q, v: 2 }], columns: [:x], target: :d, at: [11, 1] }
      ] }
    ),
    Case.new(
      rule: :R15, title: "a key over a domain and a parent neither inside the other ranges over their common values",
      rules: <<~'DL',
        relation d(n: symbol).
        relation p(n: symbol).
        relation c(x: d, v: integer) in p(x), some per x.
        d(n: :a).
        d(n: :b).
        d(n: :e).
        p(n: :b).
        p(n: :c).
        p(n: :e).
        c(x: :e, v: 1).
      DL
      expect: { findings: [{ missing: :c, key: { x: :b }, at: [3, 1] }] }
    ),
    Case.new(
      rule: :R15, title: "a two-column key over a parent ranges over the combinations its column's domain admits",
      rules: <<~'DL',
        relation narrow(name: symbol).
        relation wide_column(record: symbol, column: symbol).
        relation cell(record: narrow, column: symbol, width: integer)
            one per (record, column), in wide_column(record, column).
        narrow(name: :r).
        narrow(name: :s).
        wide_column(record: :r, column: :c).
        wide_column(record: :s, column: :c).
        wide_column(record: :t, column: :c).
        wide_column(record: :t, column: :d).
        cell(record: :r, column: :c, width: 1).
        cell(record: :t, column: :c, width: 2).
      DL
      expect: { findings: [
        { missing: :cell, key: { record: :s, column: :c }, at: [3, 1] },
        { dangling: [:cell, { record: :t, column: :c, width: 2 }], columns: [:record], target: :narrow, at: [12, 1] }
      ] }
    ),
    Case.new(
      rule: :R17, title: "a two-column key written in another order gives its missing combination in that order",
      rules: <<~'DL',
        relation narrow(name: symbol).
        relation wide_column(record: symbol, column: symbol).
        relation cell(record: narrow, column: symbol, width: integer)
            one per (column, record), in wide_column(record, column).
        narrow(name: :r).
        narrow(name: :s).
        wide_column(record: :r, column: :c).
        wide_column(record: :s, column: :c).
        wide_column(record: :t, column: :c).
        wide_column(record: :t, column: :d).
        cell(record: :r, column: :c, width: 1).
        cell(record: :t, column: :c, width: 2).
      DL
      expect: { findings: [
        { missing: :cell, key: { column: :c, record: :s }, at: [3, 1] },
        { dangling: [:cell, { record: :t, column: :c, width: 2 }], columns: [:record], target: :narrow, at: [12, 1] }
      ] }
    ),
    Case.new(
      rule: :R15, title: "a key over a domain column is filtered by a wider parent's first column",
      rules: <<~'DL',
        relation d(n: symbol).
        relation p(a: symbol, b: symbol).
        relation c(a: d, b: symbol) in p(a, b), some per a.
        d(n: :x).
        d(n: :y).
        p(a: :x, b: :k).
        c(a: :x, b: :k).
      DL
      expect: { findings: [] }
    ),
    Case.new(
      rule: :R17, title: "a key filtered by a wider parent's first column reports only the values it admits",
      rules: <<~'DL',
        relation d(n: symbol).
        relation p(a: symbol, b: symbol).
        relation c(a: d, b: symbol) in p(a, b), some per a.
        d(n: :x).
        d(n: :y).
        p(a: :x, b: :k).
      DL
      expect: { findings: [{ missing: :c, key: { a: :x }, at: [3, 1] }] }
    ),
    Case.new(
      rule: :R15, title: "a parent does not filter a key over a column after its first",
      rules: <<~'DL',
        relation d(n: symbol).
        relation p(a: symbol, b: symbol).
        relation c(a: symbol, b: d) in p(a, b), some per b.
        d(n: :x).
        p(a: :p, b: :y).
      DL
      expect: { findings: [{ missing: :c, key: { b: :x }, at: [3, 1] }] }
    ),
    Case.new(
      rule: :R15, title: "a key over a parent's columns is filtered by the domain of each column",
      rules: <<~'DL',
        relation da(n: symbol).
        relation db(n: symbol).
        relation p(a: symbol, b: symbol).
        relation c(a: da, b: db, v: integer) in p(a, b), some per (a, b).
        da(n: :x).
        db(n: :y).
        p(a: :x, b: :y).
        p(a: :x, b: :z).
        p(a: :w, b: :y).
      DL
      expect: { findings: [{ missing: :c, key: { a: :x, b: :y }, at: [4, 1] }] }
    ),
    Case.new(
      rule: :R15, title: "a row holding a parent value the domain lacks dangles from the domain alone",
      rules: <<~'DL',
        relation d(n: symbol).
        relation p(n: symbol).
        relation c(x: d, v: integer) in p(x), some per x.
        d(n: :a).
        p(n: :a).
        p(n: :q).
        c(x: :a, v: 1).
        c(x: :q, v: 2).
      DL
      expect: { findings: [{ dangling: [:c, { x: :q, v: 2 }], columns: [:x], target: :d, at: [8, 1] }] }
    ),

    Case.new(
      rule: :R17, title: "some per a one-column parent reports each parent value without a row",
      rules: <<~'DL',
        relation p(n: symbol, w: integer) lone per n.
        relation c(x: symbol, v: integer) in p(x), some per x.
        p(n: :a, w: 1).
        p(n: :b, w: 2).
        c(x: :a, v: 1).
        c(x: :a, v: 2).
      DL
      expect: { findings: [{ missing: :c, key: { x: :b }, at: [2, 1] }] }
    ),
    Case.new(
      rule: :R17, title: "some per a two-column parent holding every combination reports nothing",
      rules: <<~'DL',
        relation p(a: symbol, b: integer).
        relation c(a: symbol, b: integer, v: integer) in p(a, b), some per (b, a).
        p(a: :x, b: 1).
        p(a: :x, b: 2).
        c(a: :x, b: 1, v: 10).
        c(a: :x, b: 1, v: 11).
        c(a: :x, b: 2, v: 12).
      DL
      expect: { rows: { c: [{ a: :x, b: 1, v: 10 }, { a: :x, b: 1, v: 11 }, { a: :x, b: 2, v: 12 }] } }
    ),

    Case.new(
      rule: :R18, title: "one per a two-column parent reports a duplicate and a missing key in clause order",
      rules: <<~'DL',
        relation p(a: symbol, b: integer, w: integer) lone per (a, b).
        relation c(a: symbol, b: integer, v: integer) in p(a, b), one per (b, a).
        p(a: :x, b: 1, w: 0).
        p(a: :x, b: 2, w: 0).
        p(a: :y, b: 1, w: 0).
        c(a: :x, b: 1, v: 10).
        c(a: :x, b: 1, v: 11).
        c(a: :y, b: 1, v: 5).
      DL
      expect: { findings: [
        { duplicate: :c, key: { b: 1, a: :x },
          rows: [[:c, { a: :x, b: 1, v: 10 }], [:c, { a: :x, b: 1, v: 11 }]], at: [2, 1] },
        { missing: :c, key: { b: 2, a: :x }, at: [2, 1] }
      ] }
    ),
    Case.new(
      rule: :R18, title: "one per a one-column parent holding each value once reports nothing",
      rules: <<~'DL',
        relation p(n: symbol).
        relation c(x: symbol, v: integer) in p(x), one per x.
        p(n: :a).
        p(n: :b).
        c(x: :a, v: 1).
        c(x: :b, v: 1).
      DL
      expect: { rows: { c: [{ x: :a, v: 1 }, { x: :b, v: 1 }] } }
    ),

    Case.new(
      rule: :R17, title: "keys under a parent named out of declaration order range by the clause's order",
      rules: <<~'DL',
        relation tags(n: symbol).
        relation versions(n: integer).
        relation owner(tag: tags, ver: versions).
        relation child(ver: versions, payload: string, tag: tags)
            in owner(tag, ver), some per tag, some per ver, some per (ver, tag).
        tags(n: :a).
        tags(n: :b).
        tags(n: :u).
        versions(n: 1).
        versions(n: 2).
        versions(n: 9).
        owner(tag: :a, ver: 1).
        owner(tag: :a, ver: 2).
        owner(tag: :b, ver: 1).
        child(ver: 1, payload: "p", tag: :a).
      DL
      expect: { findings: [
        { missing: :child, key: { tag: :b }, at: [4, 1] },
        { missing: :child, key: { ver: 2 }, at: [4, 1] },
        { missing: :child, key: { ver: 9 }, at: [4, 1] },
        { missing: :child, key: { ver: 1, tag: :b }, at: [4, 1] },
        { missing: :child, key: { ver: 2, tag: :a }, at: [4, 1] }
      ] }
    ),
    Case.new(
      rule: :R17, title: "some per a later parent column ranges over the parent's values",
      rules: <<~'DL',
        relation unit(name: symbol).
        relation port(name: symbol, unit: unit, width: 1..64)
            lone per name, some per unit, in unit(unit).
        unit(name: :cpu).
        unit(name: :gpu).
        port(name: :clk, unit: :cpu, width: 1).
      DL
      expect: { findings: [{ missing: :port, key: { unit: :gpu }, at: [2, 1] }] }
    ),
    Case.new(
      rule: :R15, title: "some per a later parent column typed by another domain ranges over the values both hold",
      rules: <<~'DL',
        relation site(name: symbol).
        relation unit(name: symbol).
        relation port(name: symbol, unit: site, width: 1..64)
            lone per name, some per unit, in unit(unit).
        site(name: :cpu).
        site(name: :gpu).
        site(name: :dsp).
        unit(name: :cpu).
        unit(name: :gpu).
        unit(name: :fpu).
        port(name: :clk, unit: :cpu, width: 1).
      DL
      expect: { findings: [{ missing: :port, key: { unit: :gpu }, at: [3, 1] }] }
    ),

    Case.new(
      rule: :R20, title: "a row naming no row of a parent out of declaration order dangles in the clause's order",
      rules: <<~'DL',
        relation tags(n: symbol).
        relation versions(n: integer).
        relation owner(tag: tags, ver: versions).
        relation child(ver: versions, payload: string, tag: tags) in owner(tag, ver).
        tags(n: :a).
        tags(n: :b).
        versions(n: 1).
        versions(n: 2).
        owner(tag: :a, ver: 2).
        owner(tag: :b, ver: 1).
        child(ver: 2, payload: "q", tag: :b).
      DL
      expect: { findings: [
        { dangling: [:child, { ver: 2, payload: "q", tag: :b }], columns: %i[tag ver], target: :owner, at: [11, 1] }
      ] }
    ),
    Case.new(
      rule: :R11, title: "rows under a parent named out of declaration order order by the declaration",
      rules: <<~'DL',
        relation tags(n: symbol).
        relation versions(n: integer).
        relation owner(tag: tags, ver: versions).
        relation child(ver: versions, payload: string, tag: tags) in owner(tag, ver).
        tags(n: :a).
        tags(n: :b).
        versions(n: 1).
        versions(n: 2).
        owner(tag: :a, ver: 2).
        owner(tag: :b, ver: 1).
        child(ver: 2, payload: "x", tag: :a).
        child(ver: 1, payload: "y", tag: :b).
      DL
      expect: { rows: { child: [{ ver: 1, payload: "y", tag: :b }, { ver: 2, payload: "x", tag: :a }] } }
    ),

    Case.new(
      rule: :R20, title: "a stated row whose parent columns begin no parent row dangles",
      rules: <<~'DL',
        relation field(record: symbol, column: symbol).
        relation field_type(record: symbol, column: symbol, enum: symbol) in field(record, column).
        field(record: :r, column: :c).
        field_type(record: :r, column: :c, enum: :e).
        field_type(record: :r, column: :d, enum: :e).
      DL
      expect: { findings: [
        { dangling: [:field_type, { record: :r, column: :d, enum: :e }], columns: %i[record column],
          target: :field, at: [5, 1] }
      ] }
    ),
    Case.new(
      rule: :R20, title: "a derived row whose parent columns begin no parent row dangles at the rule",
      rules: <<~'DL',
        relation p(a: symbol, b: integer, w: integer) lone per (a, b).
        relation c(a: symbol, b: integer) in p(a, b).
        relation seen(a: symbol, b: integer).
        p(a: :x, b: 1, w: 0).
        seen(a: :x, b: 1).
        seen(a: :x, b: 2).
        c(a:, b:) if seen(a:, b:).
      DL
      expect: { findings: [{ dangling: [:c, { a: :x, b: 2 }], columns: %i[a b], target: :p, at: [7, 1] }] }
    ),
    Case.new(
      rule: :R20, title: "a misfit in a parent column gives no dangling",
      rules: <<~'DL',
        relation p(a: symbol, b: 1..3).
        relation c(a: symbol, b: 1..3, v: integer) in p(a, b).
        p(a: :x, b: 1).
        c(a: :x, b: 5, v: 0).
      DL
      expect: { findings: [{ misfit: [:c, { a: :x, b: 5, v: 0 }], column: :b, at: [4, 1] }] }
    ),
    Case.new(
      rule: :R20, title: "parent columns match the parent's columns by position, whatever their names",
      rules: <<~'DL',
        relation p(a: symbol, b: integer).
        relation c(x: symbol, y: integer) in p(x, y).
        p(a: :a, b: 1).
        c(x: :a, y: 1).
      DL
      expect: { findings: [] }
    ),

    Case.new(
      rule: :R44, title: "a parent in the relation's own node is complete before its rows are checked",
      rules: <<~'DL',
        relation p(a: symbol).
        relation c(a: symbol, b: integer) in p(a).
        p(a:) if c(a:, b: 1).
        c(a: :x, b: 1).
        c(a: :z, b: 2).
      DL
      expect: { findings: [{ dangling: [:c, { a: :z, b: 2 }], columns: [:a], target: :p, at: [5, 1] }] }
    ),

    Case.new(
      rule: :R50, title: "a relation whose parent is unclean is skipped",
      rules: <<~'DL',
        relation p(a: symbol) lone.
        relation c(a: symbol) in p(a).
        p(a: :x).
        p(a: :y).
        c(a: :zz).
      DL
      expect: { findings: [{ duplicate: :p, key: {}, rows: [[:p, { a: :x }], [:p, { a: :y }]], at: [1, 1] }],
                skipped: %i[c] }
    ),
    Case.new(
      rule: :R50, title: "a relation in its unclean parent's node is checked in full, not skipped",
      rules: <<~'DL',
        relation p(a: symbol) lone.
        relation c(a: symbol, b: integer) in p(a).
        p(a:) if c(a:, b: 1).
        p(a: :y).
        c(a: :x, b: 1).
        c(a: :z, b: 2).
      DL
      expect: { findings: [
        { duplicate: :p, key: {}, rows: [[:p, { a: :x }], [:p, { a: :y }]], at: [1, 1] },
        { dangling: [:c, { a: :z, b: 2 }], columns: [:a], target: :p, at: [6, 1] }
      ] }
    ),

    Case.new(
      rule: :R52, title: "a row dangling from its domains and its parent orders by first column, then width",
      rules: <<~'DL',
        relation d(n: symbol).
        relation e(n: symbol).
        relation p(a: symbol, b: symbol).
        relation c(x: d, y: e) in p(x, y).
        d(n: :a).
        e(n: :b).
        p(a: :a, b: :b).
        c(x: :q, y: :z).
      DL
      expect: { findings: [
        { dangling: [:c, { x: :q, y: :z }], columns: [:x], target: :d, at: [8, 1] },
        { dangling: [:c, { x: :q, y: :z }], columns: %i[x y], target: :p, at: [8, 1] },
        { dangling: [:c, { x: :q, y: :z }], columns: [:y], target: :e, at: [8, 1] }
      ] }
    ),
    Case.new(
      rule: :R52, title: "a row dangling from a column's domain and a one-column parent gives the domain's first",
      rules: <<~'DL',
        relation p(n: d).
        relation c(x: d) in p(x).
        relation d(n: symbol).
        d(n: :a).
        p(n: :a).
        c(x: :z).
      DL
      expect: { findings: [
        { dangling: [:c, { x: :z }], columns: [:x], target: :d, at: [6, 1] },
        { dangling: [:c, { x: :z }], columns: [:x], target: :p, at: [6, 1] }
      ] }
    ),
    Case.new(
      rule: :R52, title: "a row dangling from a later column's domain and a one-column parent on it gives the domain's first",
      rules: <<~'DL',
        relation d(n: symbol).
        relation p(n: symbol).
        relation c(v: integer, x: d) in p(x).
        d(n: :a).
        p(n: :a).
        c(v: 1, x: :z).
      DL
      expect: { findings: [
        { dangling: [:c, { v: 1, x: :z }], columns: [:x], target: :d, at: [6, 1] },
        { dangling: [:c, { v: 1, x: :z }], columns: [:x], target: :p, at: [6, 1] }
      ] }
    ),
    Case.new(
      rule: :R52, title: "a row dangling from a domain and a wider parent on its column orders by width",
      rules: <<~'DL',
        relation tags(n: symbol).
        relation versions(n: integer).
        relation owner(tag: tags, ver: versions).
        relation child(ver: versions, payload: string, tag: tags) in owner(tag, ver).
        tags(n: :a).
        versions(n: 1).
        owner(tag: :a, ver: 1).
        child(ver: 1, payload: "p", tag: :z).
      DL
      expect: { findings: [
        { dangling: [:child, { ver: 1, payload: "p", tag: :z }], columns: [:tag], target: :tags, at: [8, 1] },
        { dangling: [:child, { ver: 1, payload: "p", tag: :z }], columns: %i[tag ver], target: :owner, at: [8, 1] }
      ] }
    ),

    Case.new(
      rule: :R63, title: "a parent row for every child row gives no finding",
      rules: <<~'DL',
        relation record(name: symbol).
        relation field(record: record, column: symbol).
        relation field_type(record: record, column: symbol, enum: symbol) in field(record, column).
        record(name: :r).
        field(record: :r, column: :c).
        field_type(record: :r, column: :c, enum: :e).
      DL
      expect: { rows: { field_type: [{ record: :r, column: :c, enum: :e }] } }
    ),
    Case.new(
      rule: :R63, title: "each level of a three-level chain checks against the one above",
      rules: <<~'DL',
        relation a(x: symbol).
        relation b(x: symbol, y: symbol) in a(x).
        relation c(x: symbol, y: symbol, z: symbol) in b(x, y).
        a(x: :p).
        b(x: :p, y: :q).
        c(x: :p, y: :q, z: :r).
        c(x: :p, y: :r, z: :r).
      DL
      expect: { findings: [{ dangling: [:c, { x: :p, y: :r, z: :r }], columns: %i[x y], target: :b, at: [7, 1] }] }
    ),
    Case.new(
      rule: :R63, title: "a parent that is also the column's domain is one reference",
      rules: <<~'DL',
        relation p(n: symbol).
        relation c(x: p) in p(x).
        c(x: :z).
      DL
      expect: { findings: [{ dangling: [:c, { x: :z }], columns: [:x], target: :p, at: [3, 1] }] }
    ),
    Case.new(
      rule: :R63, title: "a parent column may be an interval of the parent column's base type",
      rules: <<~'DL',
        relation p(a: integer).
        relation c(a: 0..9) in p(a).
        p(a: 3).
        c(a: 3).
      DL
      expect: { rows: { c: [{ a: 3 }] } }
    ),
    Case.new(
      rule: :R63, title: "two parent clauses are a program error",
      rules: "relation p(a: symbol).\nrelation q(a: symbol).\nrelation c(a: symbol) in p(a), in q(a).\n",
      expect: { error: :ProgramError, stage: :program, at: [3, 1] }
    ),
    Case.new(
      rule: :R63, title: "an undeclared parent is a program error",
      rules: "relation c(a: symbol) in q(a).\n",
      expect: { error: :ProgramError, stage: :program, at: [1, 1] }
    ),
    Case.new(
      rule: :R63, title: "a parent column naming no column is a program error",
      rules: "relation p(a: symbol).\nrelation c(a: symbol) in p(z).\n",
      expect: { error: :ProgramError, stage: :program, at: [2, 1] }
    ),
    Case.new(
      rule: :R63, title: "a parent clause naming a column the declaration lacks is a program error",
      rules: <<~'DL',
        relation unit(name: symbol).
        relation port(name: symbol, unit: symbol) in unit(typo).
      DL
      expect: { error: :ProgramError, stage: :program, at: [2, 1] }
    ),
    Case.new(
      rule: :R63, title: "a parent clause naming a column twice is a program error",
      rules: <<~'DL',
        relation part(item: symbol, other: symbol).
        relation c(item: symbol, w: integer) in part(item, item).
      DL
      expect: { error: :ProgramError, stage: :program, at: [2, 1] }
    ),
    Case.new(
      rule: :R63, title: "a parent clause may name a column after the first",
      rules: <<~'DL',
        relation unit(name: symbol).
        relation port(name: symbol, unit: unit, width: 1..64)
            lone per name, in unit(unit).
        relation wire(from: port, to: port).
        unit(name: :cpu).
        port(name: :clk, unit: :cpu, width: 1).
        port(name: :rst, unit: :cpu, width: 1).
        wire(from: :clk, to: :rst).
      DL
      expect: { rows: { port: [{ name: :clk, unit: :cpu, width: 1 }, { name: :rst, unit: :cpu, width: 1 }],
                        wire: [{ from: :clk, to: :rst }] } }
    ),
    Case.new(
      rule: :R63, title: "a parent clause on a later column dangles once when its parent is the column's domain",
      rules: <<~'DL',
        relation unit(name: symbol).
        relation port(name: symbol, unit: unit, width: 1..64)
            lone per name, in unit(unit).
        unit(name: :cpu).
        port(name: :clk, unit: :cpu, width: 1).
        port(name: :rst, unit: :gpu, width: 1).
      DL
      expect: { findings: [
        { dangling: [:port, { name: :rst, unit: :gpu, width: 1 }], columns: [:unit], target: :unit, at: [6, 1] }
      ] }
    ),
    Case.new(
      rule: :R63, title: "parent columns are matched to the parent's first columns in the clause's order",
      rules: <<~'DL',
        relation p(a: symbol, b: integer).
        relation c(x: integer, y: string, z: symbol) in p(z, x).
        p(a: :k, b: 1).
        c(x: 1, y: "s", z: :k).
      DL
      expect: { rows: { c: [{ x: 1, y: "s", z: :k }] } }
    ),
    Case.new(
      rule: :R63, title: "parent base types are compared in the clause's order, not the declaration's",
      rules: <<~'DL',
        relation p(a: integer, b: symbol).
        relation c(x: integer, y: symbol, z: symbol) in p(z, x).
      DL
      expect: { error: :ProgramError, stage: :program, at: [2, 1] }
    ),
    Case.new(
      rule: :R63, title: "parents through later columns leading back round are a program error",
      rules: <<~'DL',
        relation a(n: symbol, up: symbol) lone per n, in b(up).
        relation b(n: symbol, up: symbol) lone per n, in a(up).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R63, title: "a parent clause on later columns still needs a key over the parent's first columns",
      rules: <<~'DL',
        relation p(a: symbol, b: symbol, w: integer).
        relation c(v: integer, x: symbol, y: symbol) in p(y, x).
      DL
      expect: { error: :ProgramError, stage: :program, at: [2, 1] }
    ),
    Case.new(
      rule: :R63, title: "more parent columns than the parent has are a program error",
      rules: "relation p(a: symbol).\nrelation c(a: symbol, b: symbol) in p(a, b).\n",
      expect: { error: :ProgramError, stage: :program, at: [2, 1] }
    ),
    Case.new(
      rule: :R63, title: "a parent column of another base type is a program error",
      rules: "relation p(a: integer).\nrelation c(a: symbol) in p(a).\n",
      expect: { error: :ProgramError, stage: :program, at: [2, 1] }
    ),
    Case.new(
      rule: :R63, title: "base types are compared through domains",
      rules: "relation d(n: symbol).\nrelation p(a: integer).\nrelation c(a: d) in p(a).\n",
      expect: { error: :ProgramError, stage: :program, at: [3, 1] }
    ),
    Case.new(
      rule: :R63, title: "parents leading back round are a program error",
      rules: "relation a(x: symbol) in b(x).\nrelation b(x: symbol, y: integer) lone per x, in c(x).\nrelation c(x: symbol) in a(x).\n",
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R63, title: "a relation that is its own parent is a program error",
      rules: "relation a(x: symbol, y: symbol) lone per x, in a(x).\n",
      expect: { error: :ProgramError, stage: :program, at: [1, 1] }
    ),
    Case.new(
      rule: :R63, title: "a parent of exactly the parent clause's columns needs no clause",
      rules: <<~'DL',
        relation p(a: symbol, b: symbol).
        relation c(a: symbol, b: symbol, v: integer) in p(a, b).
        p(a: :x, b: :y).
        c(a: :x, b: :y, v: 1).
      DL
      expect: { rows: { c: [{ a: :x, b: :y, v: 1 }] } }
    ),
    Case.new(
      rule: :R63, title: "a wider parent declaring lone per the matched columns is accepted",
      rules: <<~'DL',
        relation p(a: symbol, b: symbol, w: integer) lone per (a, b).
        relation c(a: symbol, b: symbol) in p(a, b).
        p(a: :x, b: :y, w: 1).
        c(a: :x, b: :y).
      DL
      expect: { rows: { c: [{ a: :x, b: :y }] } }
    ),
    Case.new(
      rule: :R63, title: "a wider parent declaring one per the matched column is accepted",
      rules: <<~'DL',
        relation d(n: symbol).
        relation p(a: d, w: integer) one per a.
        relation c(a: symbol) in p(a).
        d(n: :x).
        p(a: :x, w: 1).
        c(a: :x).
      DL
      expect: { rows: { c: [{ a: :x }] } }
    ),
    Case.new(
      rule: :R63, title: "a parent's key may name the matched columns in another order",
      rules: <<~'DL',
        relation p(a: symbol, b: symbol, w: integer) lone per (b, a).
        relation c(a: symbol, b: symbol) in p(a, b).
        p(a: :x, b: :y, w: 1).
        c(a: :x, b: :y).
      DL
      expect: { rows: { c: [{ a: :x, b: :y }] } }
    ),
    Case.new(
      rule: :R63, title: "a wider parent without a key over the matched columns is a program error",
      rules: "relation p(a: symbol, b: symbol, w: integer).\nrelation c(a: symbol, b: symbol) in p(a, b).\n",
      expect: { error: :ProgramError, stage: :program, at: [2, 1] }
    ),
    Case.new(
      rule: :R63, title: "a some clause over the matched column is no key of the parent",
      rules: "relation d(n: symbol).\nrelation p(a: d, w: integer) some per a.\nrelation c(a: symbol) in p(a).\n",
      expect: { error: :ProgramError, stage: :program, at: [3, 1] }
    ),
    Case.new(
      rule: :R63, title: "a parent key over the first of two matched columns is a program error",
      rules: "relation p(a: symbol, b: symbol, w: integer) lone per a.\n" \
             "relation c(a: symbol, b: symbol) in p(a, b).\n",
      expect: { error: :ProgramError, stage: :program, at: [2, 1] }
    ),
    Case.new(
      rule: :R63, title: "a lone parent without per is a program error",
      rules: "relation p(a: symbol, w: integer) lone.\nrelation c(a: symbol) in p(a).\n",
      expect: { error: :ProgramError, stage: :program, at: [2, 1] }
    ),
    Case.new(
      rule: :R63, title: "a parent key over the matched columns and one more is a program error",
      rules: "relation p(a: symbol, b: symbol, w: integer, z: integer) lone per (a, b, w).\n" \
             "relation c(a: symbol, b: symbol) in p(a, b).\n",
      expect: { error: :ProgramError, stage: :program, at: [2, 1] }
    ),
    Case.new(
      rule: :R63, title: "a domain needs no key over its first column",
      rules: <<~'DL',
        relation d(n: symbol, w: integer).
        relation c(x: d) some per x.
        d(n: :a, w: 1).
        d(n: :a, w: 2).
        c(x: :a).
      DL
      expect: { findings: [] }
    ),
    Case.new(
      rule: :R63, title: "two parent rows sharing the matched columns are a duplicate and skip the child",
      rules: <<~'DL',
        relation p(a: symbol, w: integer) lone per a.
        relation c(a: symbol, v: integer) in p(a).
        p(a: :x, w: 1).
        p(a: :x, w: 2).
        c(a: :x, v: 0).
      DL
      expect: { findings: [{ duplicate: :p, key: { a: :x }, rows: [[:p, { a: :x, w: 1 }], [:p, { a: :x, w: 2 }]],
                             at: [1, 1] }],
                skipped: %i[c] }
    ),
    Case.new(
      rule: :R63, title: "a parent clause needs a column",
      rules: "relation p(a: symbol).\nrelation c(a: symbol) in p().\n",
      expect: { error: :ParseError, stage: :program }
    )
  ].freeze
end
