# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Spec cases for LANGUAGE.md sections 6 and 7: expressions, the function
# catalogue and failures.

require_relative "case"

module StrataSpec
  BIG = 18_446_744_073_709_551_615 # 2^64 - 1, the largest integer
  LONG = "y" * 40_000
  NAME = "n" * 65_536 # a symbol name as long as a string may be

  EXPRESSION_CASES = [
    Case.new(
      rule: :R33, title: "precedence and grouping of the operators",
      rules: <<~'DL',
        relation one(x: integer).
        relation v(id: symbol, n: integer).
        one(x: 1).
        v(id: :p, n: 2 + 3 * 4 * x) if one(x:).
        v(id: :l, n: 10 - 4 - 3 * x) if one(x:).
        v(id: :g, n: (10 - 4) * x - -2) if one(x:).
        v(id: :m, n: 7 mod 4 * 3 * x) if one(x:).
        v(id: :u, n: -x * 3) if one(x:).
      DL
      expect: { rows: { v: [
        { id: :g, n: 8 }, { id: :l, n: 3 }, { id: :m, n: 9 }, { id: :p, n: 14 }, { id: :u, n: -3 }
      ] } }
    ),

    Case.new(
      rule: :R34, title: "division truncates toward zero and mod takes the dividend's sign",
      rules: <<~'DL',
        relation p(a: integer, b: integer).
        relation q(a: integer, b: integer, d: integer, m: integer).
        p(a: 7, b: 2).
        p(a: -7, b: 2).
        p(a: 7, b: -2).
        p(a: -7, b: -2).
        q(a:, b:, d: a / b, m: a mod b) if p(a:, b:).
      DL
      expect: { rows: { q: [
        { a: -7, b: -2, d: 3, m: -1 }, { a: -7, b: 2, d: -3, m: -1 },
        { a: 7, b: -2, d: -3, m: 1 }, { a: 7, b: 2, d: 3, m: 1 }
      ] } }
    ),
    Case.new(
      rule: :R34, title: "arithmetic is exact up to the largest integer",
      rules: <<~'DL',
        relation w(x: integer).
        relation big(n: integer, neg: integer).
        w(x: 4294967295).
        big(n: x * 4294967296 + x, neg: 0 - x * 4294967296 - x) if w(x:).
      DL
      expect: { rows: { big: [{ n: BIG, neg: -BIG }] } }
    ),

    Case.new(
      rule: :R35, title: "the bit functions",
      rules: <<~'DL',
        relation in(a: integer, b: integer).
        relation out(conj: integer, left: integer, right: integer).
        in(a: 12, b: 10).
        out(conj: band(a, b), left: shl(a, b), right: shr(a, 2)) if in(a:, b:).
      DL
      expect: { rows: { out: [{ conj: 8, left: 12_288, right: 3 }] } }
    ),
    Case.new(
      rule: :R35, title: "shifts by 64 or more",
      rules: <<~'DL',
        relation w(x: integer).
        relation s(r: integer, z: integer, top: integer).
        w(x: 18446744073709551615).
        s(r: shr(x, 64), z: shl(x - x, 100), top: shl(x mod 2, 63)) if w(x:).
      DL
      expect: { rows: { s: [{ r: 0, z: 0, top: 9_223_372_036_854_775_808 }] } }
    ),
    Case.new(
      rule: :R35, title: "bor and bxor are the bitwise or and exclusive or",
      rules: <<~'DL',
        relation in(a: integer, b: integer).
        relation out(disj: integer, excl: integer).
        in(a: 12, b: 10).
        out(disj: bor(a, b), excl: bxor(a, b)) if in(a:, b:).
      DL
      expect: { rows: { out: [{ disj: 14, excl: 6 }] } }
    ),
    Case.new(
      rule: :R35, title: "bor and bxor of 0 and the largest integer",
      rules: <<~'DL',
        relation w(x: integer).
        relation e(o: integer, x: integer, z: integer, n: integer).
        w(x: 18446744073709551615).
        e(o: bor(x, 0), x: bxor(x, 1), z: bxor(x, x), n: bor(x - x, 0)) if w(x:).
      DL
      expect: { rows: { e: [{ o: BIG, x: BIG - 1, z: 0, n: 0 }] } }
    ),

    Case.new(
      rule: :R36, title: "min and max of two integers or two strings",
      rules: <<~'DL',
        relation pr(a: integer, b: integer, s: string, t: string).
        relation mm(lo: integer, hi: integer, first: string).
        pr(a: 3, b: -1, s: "b", t: "a").
        mm(lo: min(a, b), hi: max(a, b), first: min(s, t)) if pr(a:, b:, s:, t:).
      DL
      expect: { rows: { mm: [{ lo: -1, hi: 3, first: "a" }] } }
    ),
    Case.new(
      rule: :R36, title: "min of two base types is a program error",
      rules: <<~'DL',
        relation pr(a: integer, s: string).
        relation m(v: integer).
        m(v: min(a, s)) if pr(a:, s:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),

    Case.new(
      rule: :R37, title: "the text functions on an ASCII string",
      rules: <<~'DL',
        relation t(s: string).
        relation len(s: string, n: integer).
        relation sub(s: string, a: string, b: string, c: string, d: string).
        relation idx(s: string, found: integer, absent: integer, empty: integer).
        relation cas(s: string, lo: string, up: string).
        relation joined(s: string, j: string, one: string).
        t(s: "heLlo").
        len(s:, n: length(s)) if t(s:).
        sub(s:, a: substr(s, 2, 3), b: substr(s, 4, 10), c: substr(s, 0, 2), d: substr(s, 3, -1))
            if t(s:).
        idx(s:, found: index(s, "l"), absent: index(s, "z"), empty: index(s, "")) if t(s:).
        cas(s:, lo: lower(s), up: upper(s)) if t(s:).
        joined(s:, j: cat(s, "-", s), one: cat(s)) if t(s:).
      DL
      expect: { rows: {
        len: [{ s: "heLlo", n: 5 }],
        sub: [{ s: "heLlo", a: "eLl", b: "lo", c: "h", d: "" }],
        idx: [{ s: "heLlo", found: 4, absent: 0, empty: 1 }],
        cas: [{ s: "heLlo", lo: "hello", up: "HELLO" }],
        joined: [{ s: "heLlo", j: "heLlo-heLlo", one: "heLlo" }]
      } }
    ),
    Case.new(
      rule: :R37, title: "the text functions count characters and case only ASCII letters",
      rules: "relation t(s: string).\n" \
             "relation f(s: string, n: integer, a: string, i: integer, lo: string, up: string).\n" \
             "t(s: \"\u00c9t\u00e9\").\n" \
             "f(s:, n: length(s), a: substr(s, 2, 1), i: index(s, \"\u00e9\"), lo: lower(s), " \
             "up: upper(s)) if t(s:).\n",
      expect: { rows: { f: [
        { s: "\u00c9t\u00e9", n: 3, a: "t", i: 3, lo: "\u00c9t\u00e9", up: "\u00c9T\u00e9" }
      ] } }
    ),
    Case.new(
      rule: :R37, title: "string gives an integer in decimal, a symbol's name and a string itself",
      rules: <<~'DL',
        relation r(id: symbol, n: integer, b: 0..0xffffffffffffffff, t: string).
        relation txt(id: string, neg: string, zero: string, big: string, least: string, t: string).
        r(id: :iob, n: -12, b: 0xffffffffffffffff, t: "a\"b").
        txt(id: string(id), neg: string(n), zero: string(n - n), big: string(b),
            least: string(0 - b), t: string(t)) if r(id:, n:, b:, t:).
      DL
      expect: { rows: { txt: [{
        id: "iob", neg: "-12", zero: "0", big: "18446744073709551615",
        least: "-18446744073709551615", t: "a\"b"
      }] } }
    ),
    Case.new(
      rule: :R37, title: "string lets a rule test the spelling of a symbol",
      rules: <<~'DL',
        relation dev(id: symbol).
        relation io(id: symbol).
        dev(id: :iob).
        dev(id: :mem).
        dev(id: :io).
        io(id:) if dev(id:), substr(string(id), 1, 2) = "io", length(string(id)) > 2.
      DL
      expect: { rows: { io: [{ id: :iob }] } }
    ),
    Case.new(
      rule: :R37, title: "string of a symbol whose name is 65,536 bytes long",
      rules: "relation s(id: symbol).\nrelation n(len: integer).\n" \
             "s(id: :#{NAME}).\nn(len: length(string(id))) if s(id:).\n",
      expect: { rows: { n: [{ len: 65_536 }] } }
    ),
    Case.new(
      rule: :R37, title: "hex pads lower-case digits to the width and never truncates",
      rules: <<~'DL',
        relation w(x: integer, b: integer).
        relation hx(a: string, b: string, c: string, z: string, zz: string, top: string, wide: string).
        w(x: 255, b: 18446744073709551615).
        hx(a: hex(x, 4), b: hex(x, 1), c: hex(x, 0), z: hex(x - x, 0), zz: hex(x - x, 3),
           top: hex(b, 0), wide: hex(b, 20)) if w(x:, b:).
      DL
      expect: { rows: { hx: [{
        a: "00ff", b: "ff", c: "ff", z: "0", zz: "000",
        top: "ffffffffffffffff", wide: "0000ffffffffffffffff"
      }] } }
    ),
    Case.new(
      rule: :R37, title: "oct pads octal digits to the width",
      rules: <<~'DL',
        relation w(x: integer, b: integer).
        relation oc(a: string, eight: string, c: string, d: string, z: string, top: string).
        w(x: 255, b: 18446744073709551615).
        oc(a: oct(x, 0), eight: oct(8, 0), c: oct(x, 6), d: oct(x, 3), z: oct(x - x, 1),
           top: oct(b, 0)) if w(x:, b:).
      DL
      expect: { rows: { oc: [{
        a: "377", eight: "10", c: "000377", d: "377", z: "0",
        top: "1777777777777777777777"
      }] } }
    ),
    Case.new(
      rule: :R37, title: "hex and oct take a width of 65,536",
      rules: <<~'DL',
        relation w(x: integer).
        relation n(h: integer, o: integer, last: string).
        w(x: 10).
        n(h: length(hex(x, 65536)), o: length(oct(x, 65536)), last: substr(hex(x, 65536), 65535, 5))
            if w(x:).
      DL
      expect: { rows: { n: [{ h: 65_536, o: 65_536, last: "0a" }] } }
    ),
    Case.new(
      rule: :R37, title: "symbol gives the symbol of a lower-case, a mixed-case and a capitalised spelling",
      rules: <<~'DL',
        relation t(s: string).
        relation sym(s: string, v: symbol, ok: integer).
        t(s: "abc").
        t(s: "hasOwnProperty").
        t(s: "Has").
        t(s: "x_9").
        t(s: "if").
        sym(s:, v: symbol(s), ok: is_symbol(s)) if t(s:).
      DL
      expect: { rows: { sym: [
        { s: "Has", v: :Has, ok: 1 },
        { s: "abc", v: :abc, ok: 1 },
        { s: "hasOwnProperty", v: :hasOwnProperty, ok: 1 },
        { s: "if", v: :if, ok: 1 },
        { s: "x_9", v: :x_9, ok: 1 }
      ] } }
    ),
    Case.new(
      rule: :R37, title: "is_symbol is 0 for a text that spells no symbol",
      # An interpolating heredoc, unlike the others, so that a Ruby escape
      # puts an e-acute in the source while this file stays ASCII; "a\\n" then
      # reaches the source as the R8 escape for a line feed.
      rules: <<~DL,
        relation t(s: string).
        relation f(s: string, ok: integer).
        t(s: "").
        t(s: "1a").
        t(s: "a b").
        t(s: ":a").
        t(s: "_a").
        t(s: "a-b").
        t(s: "a\\n").
        t(s: "\u00e9").
        f(s:, ok: is_symbol(s)) if t(s:).
      DL
      expect: { rows: { f: [
        { s: "", ok: 0 }, { s: "1a", ok: 0 }, { s: ":a", ok: 0 }, { s: "_a", ok: 0 },
        { s: "a\n", ok: 0 }, { s: "a b", ok: 0 }, { s: "a-b", ok: 0 }, { s: "\u00e9", ok: 0 }
      ] } }
    ),
    Case.new(
      rule: :R37, title: "symbol inverts string on symbols",
      rules: <<~'DL',
        relation s(x: symbol).
        relation back(x: symbol, y: symbol).
        relation same(x: symbol).
        s(x: :hasOwnProperty).
        s(x: :if).
        s(x: :Z9).
        back(x:, y: symbol(string(x))) if s(x:).
        same(x:) if s(x:), symbol(string(x)) = x.
      DL
      expect: { rows: {
        back: [{ x: :Z9, y: :Z9 }, { x: :hasOwnProperty, y: :hasOwnProperty }, { x: :if, y: :if }],
        same: [{ x: :Z9 }, { x: :hasOwnProperty }, { x: :if }]
      } }
    ),
    Case.new(
      rule: :R37, title: "symbol inverts string on a symbol whose name is 65,536 bytes long",
      rules: "relation s(x: symbol).\nrelation same(x: symbol).\n" \
             "s(x: :#{NAME}).\nsame(x:) if s(x:), symbol(string(x)) = x.\n",
      expect: { rows: { same: [{ x: NAME.to_sym }] } }
    ),
    Case.new(
      rule: :R37, title: "a symbol whose name is over 65,536 bytes has no text for symbol to invert",
      rules: "relation s(x: symbol).\nrelation same(x: symbol).\n" \
             "s(x: :#{NAME}n).\nsame(x:) if s(x:), symbol(string(x)) = x.\n",
      expect: { findings: [{ failure: :string, operands: [:"#{NAME}n"] }] }
    ),
    Case.new(
      rule: :R37, title: "a symbol made by symbol in a head is checked against its domain",
      rules: <<~'DL',
        relation member(name: symbol).
        relation use(m: member).
        relation w(s: string).
        member(name: :toString).
        w(s: "toString").
        w(s: "valueOf").
        use(m: symbol(s)) if w(s:).
      DL
      expect: { findings: [{ dangling: [:use, { m: :valueOf }], columns: [:m], target: :member }] }
    ),
    Case.new(
      rule: :R37, title: "a symbol made by symbol in a head joins its domain",
      rules: <<~'DL',
        relation member(name: symbol).
        relation use(m: member).
        relation w(s: string).
        member(name: :toString).
        w(s: "toString").
        use(m: symbol(s)) if w(s:).
      DL
      expect: { rows: { use: [{ m: :toString }] } }
    ),

    Case.new(
      rule: :R38, title: "a function outside the catalogue is a program error",
      rules: <<~'DL',
        relation w(x: integer).
        relation o(n: integer).
        o(n: bnot(x)) if w(x:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "a call with the wrong number of arguments is a program error",
      rules: <<~'DL',
        relation t(s: string).
        relation o(s: string).
        o(s: substr(s, 1)) if t(s:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "cat without arguments is a program error",
      rules: <<~'DL',
        relation t(s: string).
        relation o(s: string, c: string).
        o(s:, c: cat()) if t(s:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "an argument of the wrong base type is a program error",
      rules: <<~'DL',
        relation w(x: integer).
        relation o(n: integer).
        o(n: length(x)) if w(x:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "string with two arguments is a program error",
      rules: <<~'DL',
        relation w(x: integer).
        relation o(s: string).
        o(s: string(x, x)) if w(x:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "hex of a string is a program error",
      rules: <<~'DL',
        relation t(s: string).
        relation o(s: string).
        o(s: hex(s, 2)) if t(s:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "hex with one argument is a program error",
      rules: <<~'DL',
        relation w(x: integer).
        relation o(s: string).
        o(s: hex(x)) if w(x:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "bor of a symbol is a program error",
      rules: <<~'DL',
        relation t(id: symbol, n: integer).
        relation o(n: integer).
        o(n: bor(id, n)) if t(id:, n:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "string gives a string, which an integer column refuses",
      rules: <<~'DL',
        relation w(x: integer).
        relation o(n: integer).
        o(n: string(x)) if w(x:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "min with one argument and no braces is a program error",
      rules: <<~'DL',
        relation w(x: integer).
        relation o(n: integer).
        o(n: min(x)) if w(x:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "symbol of an integer is a program error",
      rules: <<~'DL',
        relation w(x: integer).
        relation o(v: symbol).
        o(v: symbol(x)) if w(x:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "symbol of a symbol is a program error",
      rules: <<~'DL',
        relation w(x: symbol).
        relation o(v: symbol).
        o(v: symbol(x)) if w(x:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "is_symbol of a symbol is a program error",
      rules: <<~'DL',
        relation w(x: symbol).
        relation o(n: integer).
        o(n: is_symbol(x)) if w(x:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "symbol gives a symbol, which a string column refuses",
      rules: <<~'DL',
        relation w(s: string).
        relation o(t: string).
        o(t: symbol(s)) if w(s:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),

    Case.new(
      rule: :R39, title: "division by zero in a head is a failure at the rule",
      rules: <<~'DL',
        relation p(n: integer, d: integer).
        relation q(n: integer, r: integer).
        p(n: 6, d: 0).
        q(n:, r: n / d) if p(n:, d:).
      DL
      expect: { findings: [{ failure: :/, operands: [6, 0], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "mod by zero fails",
      rules: <<~'DL',
        relation p(n: integer, d: integer).
        relation q(n: integer, r: integer).
        p(n: 6, d: 0).
        q(n:, r: n mod d) if p(n:, d:).
      DL
      expect: { findings: [{ failure: :mod, operands: [6, 0], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "a sum past the largest integer fails",
      rules: <<~'DL',
        relation top(x: integer).
        relation big(v: integer).
        top(x: 18446744073709551615).
        big(v: x + 1) if top(x:).
      DL
      expect: { findings: [{ failure: :+, operands: [BIG, 1], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "a difference past the least integer fails",
      rules: <<~'DL',
        relation bot(x: integer).
        relation low(v: integer).
        bot(x: -18446744073709551615).
        low(v: x - 1) if bot(x:).
      DL
      expect: { findings: [{ failure: :-, operands: [-BIG, 1], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "a product past the largest integer fails",
      rules: <<~'DL',
        relation w(x: integer).
        relation sq(v: integer).
        w(x: 4294967296).
        sq(v: x * x) if w(x:).
      DL
      expect: { findings: [{ failure: :*, operands: [4_294_967_296, 4_294_967_296], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "shl past the largest integer fails",
      rules: <<~'DL',
        relation w(x: integer).
        relation s(v: integer).
        w(x: 1).
        s(v: shl(x, 64)) if w(x:).
      DL
      expect: { findings: [{ failure: :shl, operands: [1, 64], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "a bit function with a negative operand fails",
      rules: <<~'DL',
        relation w(x: integer).
        relation s(v: integer).
        w(x: -1).
        s(v: band(x, 3)) if w(x:).
      DL
      expect: { findings: [{ failure: :band, operands: [-1, 3], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "bor with a negative operand fails",
      rules: <<~'DL',
        relation w(x: integer).
        relation s(v: integer).
        w(x: -1).
        s(v: bor(x, 3)) if w(x:).
      DL
      expect: { findings: [{ failure: :bor, operands: [-1, 3], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "bxor with a negative second operand fails",
      rules: <<~'DL',
        relation w(x: integer).
        relation s(v: integer).
        w(x: -1).
        s(v: bxor(3, x)) if w(x:).
      DL
      expect: { findings: [{ failure: :bxor, operands: [3, -1], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "hex of a negative value fails",
      rules: <<~'DL',
        relation w(x: integer).
        relation s(v: string).
        w(x: -1).
        s(v: hex(x, 2)) if w(x:).
      DL
      expect: { findings: [{ failure: :hex, operands: [-1, 2], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "oct of a negative value fails",
      rules: <<~'DL',
        relation w(x: integer).
        relation s(v: string).
        w(x: -8).
        s(v: oct(x, 0)) if w(x:).
      DL
      expect: { findings: [{ failure: :oct, operands: [-8, 0], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "hex with a negative width fails",
      rules: <<~'DL',
        relation w(x: integer).
        relation s(v: string).
        w(x: 0).
        s(v: hex(x, x - 1)) if w(x:).
      DL
      expect: { findings: [{ failure: :hex, operands: [0, -1], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "string of a symbol whose name is over 65,536 bytes fails",
      rules: "relation s(id: symbol).\nrelation t(x: string).\n" \
             "s(id: :#{NAME}n).\nt(x: string(id)) if s(id:).\n",
      expect: { findings: [{ failure: :string, operands: [:"#{NAME}n"], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "oct with a negative width fails",
      rules: <<~'DL',
        relation w(x: integer).
        relation s(v: string).
        w(x: 8).
        s(v: oct(x, 0 - 1)) if w(x:).
      DL
      expect: { findings: [{ failure: :oct, operands: [8, -1], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "hex with a width above 65,536 fails",
      rules: <<~'DL',
        relation w(x: integer).
        relation s(v: string).
        w(x: 1).
        s(v: hex(x, 65537)) if w(x:).
      DL
      expect: { findings: [{ failure: :hex, operands: [1, 65_537], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "oct with the largest width fails without padding",
      rules: <<~'DL',
        relation w(x: integer, n: integer).
        relation s(v: string).
        w(x: 1, n: 18446744073709551615).
        s(v: oct(x, n)) if w(x:, n:).
      DL
      expect: { findings: [{ failure: :oct, operands: [1, BIG], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "cat past 65,536 bytes fails",
      rules: "relation t(s: string).\nrelation d(s: string).\n" \
             "t(s: \"#{LONG}\").\nd(s: cat(s, s)) if t(s:).\n",
      expect: { findings: [{ failure: :cat, operands: [LONG, LONG], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "a sum aggregate past the largest integer fails with its exact total",
      rules: <<~'DL',
        relation v(id: symbol, n: integer).
        relation total(n: integer).
        v(id: :a, n: 18446744073709551615).
        v(id: :b, n: 1).
        total(n:) if n = sum(x) { v(n: x) }.
      DL
      expect: { findings: [{ failure: :sum, operands: [BIG + 1], at: [5, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "symbol of the empty string fails",
      rules: <<~'DL',
        relation w(s: string).
        relation o(v: symbol).
        w(s: "").
        o(v: symbol(s)) if w(s:).
      DL
      expect: { findings: [{ failure: :symbol, operands: [""] }] }
    ),
    Case.new(
      rule: :R39, title: "symbol of a text starting with a digit fails",
      rules: <<~'DL',
        relation w(s: string).
        relation o(v: symbol).
        w(s: "1a").
        o(v: symbol(s)) if w(s:).
      DL
      expect: { findings: [{ failure: :symbol, operands: ["1a"] }] }
    ),
    Case.new(
      rule: :R39, title: "symbol of a text holding a space fails",
      rules: <<~'DL',
        relation w(s: string).
        relation o(v: symbol).
        w(s: "a b").
        o(v: symbol(s)) if w(s:).
      DL
      expect: { findings: [{ failure: :symbol, operands: ["a b"] }] }
    ),
    Case.new(
      rule: :R39, title: "symbol of a name followed by a line feed fails",
      rules: <<~'DL',
        relation w(s: string).
        relation o(v: symbol).
        w(s: "a\n").
        o(v: symbol(s)) if w(s:).
      DL
      expect: { findings: [{ failure: :symbol, operands: ["a\n"] }] }
    ),
    Case.new(
      rule: :R40, title: "is_symbol guards a symbol call written before it",
      rules: <<~'DL',
        relation w(s: string).
        relation k(v: symbol).
        w(s: "ok").
        w(s: "1a").
        w(s: "Ok").
        k(v:) if w(s:), v = symbol(s), is_symbol(s) = 1.
      DL
      expect: { rows: { k: [{ v: :Ok }, { v: :ok }] } }
    ),
    Case.new(
      rule: :R40, title: "a failing constraint gives only its failure",
      rules: <<~'DL',
        relation p(n: integer, d: integer).
        p(n: 6, d: 0).
        p(n: 9, d: 1).
        forbid ratio if p(n:, d:), n / d > 2.
      DL
      expect: { findings: [{ failure: :/, operands: [6, 0], at: [4, 1] }] }
    ),

    Case.new(
      rule: :R40, title: "a guard written after a division protects it",
      rules: <<~'DL',
        relation p(n: integer, d: integer).
        relation q(n: integer, r: integer).
        p(n: 6, d: 0).
        p(n: 6, d: 3).
        q(n:, r: n / d) if p(n:, d:), d != 0.
      DL
      expect: { rows: { q: [{ n: 6, r: 2 }] } }
    ),
    Case.new(
      rule: :R40, title: "a false failable literal drops the binding though another fails",
      rules: <<~'DL',
        relation p(n: integer, d: integer, m: integer, e: integer).
        p(n: 1, d: 1, m: 5, e: 0).
        forbid f if p(n:, d:, m:, e:), n / d > 2, m / e > 1.
      DL
      expect: { rows: { p: [{ n: 1, d: 1, m: 5, e: 0 }] } }
    ),
    Case.new(
      rule: :R40, title: "a false literal drops a binding whose assignment failed",
      rules: <<~'DL',
        relation p(n: integer, m: integer, e: integer).
        p(n: 1, m: 5, e: 0).
        forbid g if p(n:, m:, e:), q = m / e, n > 5.
      DL
      expect: { rows: { p: [{ n: 1, m: 5, e: 0 }] } }
    ),
    Case.new(
      rule: :R40, title: "a literal reading a failed variable fails",
      rules: <<~'DL',
        relation p(n: integer, m: integer, e: integer).
        p(n: 1, m: 5, e: 0).
        forbid h if p(n:, m:, e:), q = m / e, q > 5.
      DL
      expect: { findings: [{ failure: :/, operands: [5, 0], at: [3, 1] }] }
    ),
    Case.new(
      rule: :R40, title: "a binding that fails only in a later round of recursion fails",
      rules: <<~'DL',
        relation start(n: integer).
        relation down(n: integer).
        start(n: 3).
        down(n:) if start(n:).
        down(n: n - 1) if down(n:), 6 / n > 0.
      DL
      expect: { findings: [{ failure: :/, operands: [6, 0], at: [5, 1] }] }
    )
  ].freeze
end
