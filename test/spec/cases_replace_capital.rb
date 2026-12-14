# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Spec cases for the text functions replace and capital (LANGUAGE.md R37
# to R39): the occurrences and pieces they share, the empty pattern and
# the size of a result, and the spellings of a snake_case name they
# compose to.

require_relative "case"

module StrataSpec
  REPLACE_CASES = [
    Case.new(
      rule: :R37, title: "replace puts its third text between the pieces, never searching the result",
      rules: <<~'DL',
        relation job(s: string, t: string, u: string).
        relation r(s: string, t: string, u: string, v: string).
        job(s: "aaa", t: "aa", u: "b").
        job(s: "a_b", t: "_", u: "__").
        job(s: " a  b ", t: " ", u: "_").
        job(s: "one, two, three", t: ", ", u: "/").
        r(s:, t:, u:, v: replace(s, t, u)) if job(s:, t:, u:).
      DL
      expect: { rows: { r: [
        { s: " a  b ", t: " ", u: "_", v: "_a__b_" },
        { s: "a_b", t: "_", u: "__", v: "a__b" },
        { s: "aaa", t: "aa", u: "b", v: "ba" },
        { s: "one, two, three", t: ", ", u: "/", v: "one/two/three" }
      ] } }
    ),
    Case.new(
      rule: :R37, title: "replace gives s when t does not occur, is longer than s, or s is empty",
      rules: <<~'DL',
        relation job(s: string, t: string).
        relation r(s: string, t: string, v: string).
        job(s: "abc", t: "x").
        job(s: "ab", t: "abc").
        job(s: "", t: "a").
        r(s:, t:, v: replace(s, t, "z")) if job(s:, t:).
      DL
      expect: { rows: { r: [
        { s: "", t: "a", v: "" }, { s: "ab", t: "abc", v: "ab" }, { s: "abc", t: "x", v: "abc" }
      ] } }
    ),
    Case.new(
      rule: :R37, title: "replace takes a backslash and a digit in its third text as themselves",
      rules: <<~'DL',
        relation w(s: string).
        relation r(v: string, n: integer).
        w(s: "x_y").
        r(v:, n: length(v)) if w(s:), v = replace(s, "_", "\\0").
      DL
      expect: { rows: { r: [{ v: "x\\0y", n: 4 }] } }
    ),
    Case.new(
      rule: :R37, title: "replace finds and puts characters beyond ASCII",
      rules: "relation w(s: string).\n" \
             "relation r(a: string, b: string).\n" \
             "w(s: \"caf\u00e9 \u00e9t\u00e9\").\n" \
             "r(a: replace(s, \"\u00e9\", \"e\"), b: replace(s, \" \", \"\u4e2d\")) if w(s:).\n",
      expect: { rows: { r: [{ a: "cafe ete", b: "caf\u00e9\u4e2d\u00e9t\u00e9" }] } }
    ),
    Case.new(
      rule: :R37, title: "replace may give exactly 65,536 bytes",
      rules: "relation w(s: string).\nrelation r(n: integer, last: string).\n" \
             "w(s: \"#{'a' * 32_768}\").\n" \
             "r(n: length(v), last: substr(v, 65535, 5)) if w(s:), v = replace(s, \"a\", \"aa\").\n",
      expect: { rows: { r: [{ n: 65_536, last: "aa" }] } }
    ),
    Case.new(
      rule: :R37, title: "replace counts bytes: 32,768 two-byte characters are 65,536 bytes",
      rules: "relation w(s: string).\nrelation r(n: integer).\n" \
             "w(s: \"#{"\u00e9" * 16_384}\").\n" \
             "r(n: length(replace(s, \"\u00e9\", \"\u00e9\u00e9\"))) if w(s:).\n",
      expect: { rows: { r: [{ n: 32_768 }] } }
    ),
    Case.new(
      rule: :R37, title: "capital maps the first character of each non-empty piece",
      rules: <<~'DL',
        relation job(s: string, sep: string).
        relation c(s: string, sep: string, v: string).
        job(s: "line_width", sep: "_").
        job(s: "a__b", sep: "_").
        job(s: "abab", sep: "ab").
        job(s: "line_width", sep: "").
        job(s: "__a__2b_", sep: "_").
        job(s: " a  b ", sep: " ").
        job(s: "FRAME_x", sep: "_").
        job(s: "", sep: "_").
        job(s: "ab-cd--ef", sep: "--").
        c(s:, sep:, v: capital(s, sep)) if job(s:, sep:).
      DL
      expect: { rows: { c: [
        { s: "", sep: "_", v: "" },
        { s: " a  b ", sep: " ", v: " A  B " },
        { s: "FRAME_x", sep: "_", v: "FRAME_X" },
        { s: "__a__2b_", sep: "_", v: "__A__2b_" },
        { s: "a__b", sep: "_", v: "A__B" },
        { s: "ab-cd--ef", sep: "--", v: "Ab-cd--Ef" },
        { s: "abab", sep: "ab", v: "abab" },
        { s: "line_width", sep: "", v: "Line_width" },
        { s: "line_width", sep: "_", v: "Line_Width" }
      ] } }
    ),
    Case.new(
      rule: :R37, title: "capital maps ASCII letters only",
      rules: "relation w(s: string).\nrelation c(v: string).\n" \
             "w(s: \"\u00e9t\u00e9_x\").\n" \
             "c(v: capital(s, \"_\")) if w(s:).\n",
      expect: { rows: { c: [{ v: "\u00e9t\u00e9_X" }] } }
    ),
    Case.new(
      rule: :R37, title: "a separator holding an upper-case letter can make an occurrence capital did not find",
      rules: <<~'DL',
        relation w(s: string).
        relation c(v: string, back: string).
        w(s: "aAA").
        c(v:, back: replace(v, "AA", "_")) if w(s:), v = capital(s, "AA").
      DL
      expect: { rows: { c: [{ v: "AAA", back: "_A" }] } }
    ),
    Case.new(
      rule: :R37, title: "replace and capital write the spellings of a snake_case name",
      rules: <<~'DL',
        relation ident(name: symbol).
        relation spelling(name: ident, pascal: string, camel: string,
                          capitalised: string, plain: string).
        relation other(name: ident, kebab: string, label: string, sym: symbol).
        ident(name: :line_width).
        spelling(name:, pascal:, camel:, capitalised:, plain:) if
            ident(name:), s = string(name),
            pascal = replace(capital(s, "_"), "_", ""),
            camel = replace(cat(lower(substr(s, 1, 1)), substr(capital(s, "_"), 2, length(s))), "_", ""),
            capitalised = capital(s, ""),
            plain = lower(s).
        other(name:, kebab: replace(s, "_", "-"), label: replace(capital(s, "_"), "_", " "),
              sym: symbol(replace(capital(s, "_"), "_", ""))) if ident(name:), s = string(name).
      DL
      expect: { rows: {
        spelling: [{ name: :line_width, pascal: "LineWidth", camel: "lineWidth",
                     capitalised: "Line_width", plain: "line_width" }],
        other: [{ name: :line_width, kebab: "line-width", label: "Line Width", sym: :LineWidth }]
      } }
    ),

    Case.new(
      rule: :R38, title: "replace with two arguments is a program error",
      rules: <<~'DL',
        relation w(s: string).
        relation o(s: string).
        o(s: replace(s, "_")) if w(s:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "replace of an integer is a program error",
      rules: <<~'DL',
        relation w(x: integer).
        relation o(s: string).
        o(s: replace("a_b", "_", x)) if w(x:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "capital with three arguments is a program error",
      rules: <<~'DL',
        relation w(s: string).
        relation o(s: string).
        o(s: capital(s, "_", "-")) if w(s:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "capital of a symbol is a program error",
      rules: <<~'DL',
        relation w(x: symbol).
        relation o(s: string).
        o(s: capital(x, "_")) if w(x:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "capital gives a string, which an integer column refuses",
      rules: <<~'DL',
        relation w(s: string).
        relation o(n: integer).
        o(n: capital(s, "_")) if w(s:).
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R38, title: "a relation named replace stands beside the function",
      rules: <<~'DL',
        relation replace(s: string).
        relation w(s: string).
        replace(s: "a_b").
        w(s: replace(s, "_", "-")) if replace(s:).
      DL
      expect: { rows: { replace: [{ s: "a_b" }], w: [{ s: "a-b" }] } }
    ),

    Case.new(
      rule: :R39, title: "replace with an empty pattern fails",
      rules: <<~'DL',
        relation w(s: string).
        relation o(v: string).
        w(s: "ab").
        o(v: replace(s, "", "x")) if w(s:).
      DL
      expect: { findings: [{ failure: :replace, operands: ["ab", "", "x"], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "replace past 65,536 bytes fails",
      rules: "relation w(s: string).\nrelation o(n: integer).\n" \
             "w(s: \"#{'a' * 32_769}\").\n" \
             "o(n: length(replace(s, \"a\", \"aa\"))) if w(s:).\n",
      expect: { findings: [{ failure: :replace, operands: ["a" * 32_769, "a", "aa"], at: [4, 1] }] }
    ),
    Case.new(
      rule: :R39, title: "replace past 65,536 bytes in fewer characters fails",
      rules: "relation w(s: string).\nrelation o(n: integer).\n" \
             "w(s: \"#{"\u00e9" * 16_385}\").\n" \
             "o(n: length(replace(s, \"\u00e9\", \"\u00e9\u00e9\"))) if w(s:).\n",
      expect: { findings: [
        { failure: :replace, operands: ["\u00e9" * 16_385, "\u00e9", "\u00e9\u00e9"], at: [4, 1] }
      ] }
    ),
    Case.new(
      rule: :R40, title: "a false literal drops a binding whose replace failed",
      rules: <<~'DL',
        relation w(s: string).
        relation o(v: string).
        w(s: "ab").
        o(v:) if w(s:), v = replace(s, "", "x"), s = "zz".
      DL
      expect: { rows: { o: [] } }
    )
  ].freeze
end
