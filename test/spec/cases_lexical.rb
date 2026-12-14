# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Spec cases for LANGUAGE.md sections 1 and 2: sources, lexical syntax,
# values and their order.

require_relative "case"

module StrataSpec
  LEXICAL_CASES = [
    Case.new(
      rule: :R1, title: "a NUL in a rules source is a source error",
      rules: "relation a(x: integer).\0\n",
      expect: { error: :SourceError, stage: :program }
    ),
    Case.new(
      rule: :R1, title: "a rules source that is not UTF-8 is a source error",
      rules: "relation a(x: string).\na(x: \"\xFF\").\n",
      expect: { error: :SourceError, stage: :program }
    ),
    Case.new(
      rule: :R1, title: "a NUL in a facts source is a source error when the database is built",
      rules: "relation a(x: integer).\n",
      facts: ["a(x: 1).\0\n"],
      expect: { error: :SourceError, stage: :database }
    ),
    Case.new(
      rule: :R1, title: "a source of exactly 16 MiB is accepted",
      rules: "#" * 16_777_216,
      expect: { rows: {} }
    ),
    Case.new(
      rule: :R1, title: "a source one byte over 16 MiB is a source error",
      rules: "#" * 16_777_217,
      expect: { error: :SourceError, stage: :program }
    ),

    Case.new(
      rule: :R2, title: "a declaration in a facts source is a parse error",
      rules: "relation a(x: integer).\n",
      facts: ["relation b(y: integer).\n"],
      expect: { error: :ParseError, stage: :database }
    ),
    Case.new(
      rule: :R2, title: "a rule in a facts source is a parse error",
      rules: "relation a(x: integer).\nrelation b(x: integer).\n",
      facts: ["a(x: 1).\nb(x: 1) if a(x: 1).\n"],
      expect: { error: :ParseError, stage: :database }
    ),
    Case.new(
      rule: :R2, title: "a facts source holds facts and blocks",
      rules: <<~'DL',
        relation entry(id: symbol).
        relation cite(entry: entry, line: integer).
      DL
      facts: [<<~'DL'],
        entry(id: :a).
        entry(id: :b) {
          cite(line: 3).
        }
      DL
      expect: { rows: { entry: [{ id: :a }, { id: :b }], cite: [{ entry: :b, line: 3 }] } }
    ),

    Case.new(
      rule: :R3, title: "a character that starts no token is a parse error at its location",
      rules: "relation a(x: integer).\n  a(x: 1) @\n",
      expect: { error: :ParseError, stage: :program, at: [2, 11] }
    ),
    Case.new(
      rule: :R3, title: "a tab counts one column",
      rules: "relation a(x: integer).\n\ta(x: 1) @\n",
      expect: { error: :ParseError, stage: :program, at: [2, 10] }
    ),
    Case.new(
      rule: :R3, title: "columns count characters, not bytes",
      rules: "relation a(x: string).\na(x: \"\u00e9\u00e9\") @\n",
      expect: { error: :ParseError, stage: :program, at: [2, 12] }
    ),
    Case.new(
      rule: :R3, title: "a hash starts a comment outside a string only",
      rules: <<~'DL',
        # a comment with "an unclosed quote
        relation a(x: string). # a trailing comment
        a(x: "# not a comment").
      DL
      expect: { rows: { a: [{ x: "# not a comment" }] } }
    ),
    Case.new(
      rule: :R3, title: "an upper-case letter starts no token",
      rules: "relation A(x: integer).\n",
      expect: { error: :ParseError, stage: :program, at: [1, 10] }
    ),

    Case.new(
      rule: :R4, title: "a reserved word cannot name a column",
      rules: "relation a(not: integer).\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R4, title: "a reserved word cannot name a variable",
      rules: <<~'DL',
        relation a(x: integer).
        relation b(x: integer).
        b(x: mod) if a(x: mod).
      DL
      expect: { error: :ParseError, stage: :program, at: [3, 6] }
    ),
    Case.new(
      rule: :R4, title: "relation is an ordinary name away from the start of a declaration",
      rules: <<~'DL',
        relation fact(name: symbol, relation: symbol).
        relation tagged(relation: symbol).
        fact(name: :a, relation: :register).
        tagged(relation:) if fact(relation:).
      DL
      expect: { rows: { tagged: [{ relation: :register }] } }
    ),
    Case.new(
      rule: :R4, title: "a relation may be named relation",
      rules: <<~'DL',
        relation relation(x: integer).
        relation(x: 1).
      DL
      expect: { rows: { relation: [{ x: 1 }] } }
    ),
    Case.new(
      rule: :R4, title: "count is an ordinary name for a relation, a column and a variable",
      rules: <<~'DL',
        relation count(count: integer).
        relation total(n: integer).
        count(count: 2).
        count(count: 3).
        total(n:) if n = sum(count) { count(count:) }.
      DL
      expect: { rows: { total: [{ n: 5 }] } }
    ),
    Case.new(
      rule: :R4, title: "a relation name cannot hold an upper-case letter",
      rules: "relation aB(x: symbol).\n",
      expect: { error: :ParseError, stage: :program }
    ),

    Case.new(
      rule: :R5, title: "a colon after a column token begins a symbol",
      rules: "relation a(x: symbol).\na(x::b).\n",
      expect: { rows: { a: [{ x: :b }] } }
    ),
    Case.new(
      rule: :R5, title: "whitespace before the colon of a column is a parse error",
      rules: "relation a(x : integer).\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R5, title: "a column token touching a mixed-case symbol",
      rules: "relation a(x: symbol).\na(x::Foo).\n",
      expect: { rows: { a: [{ x: :Foo }] } }
    ),

    Case.new(
      rule: :R6, title: "integer literals in four bases and negated",
      rules: <<~'DL',
        relation n(id: symbol, v: integer).
        n(id: :d, v: 255).
        n(id: :h, v: 0xfF).
        n(id: :o, v: 0o377).
        n(id: :b, v: 0b11111111).
        n(id: :neg, v: -0x10).
        n(id: :z, v: -0).
        n(id: :max, v: 18446744073709551615).
        n(id: :min, v: -18446744073709551615).
      DL
      expect: { rows: { n: [
        { id: :b, v: 255 }, { id: :d, v: 255 }, { id: :h, v: 255 },
        { id: :max, v: 18_446_744_073_709_551_615 },
        { id: :min, v: -18_446_744_073_709_551_615 },
        { id: :neg, v: -16 }, { id: :o, v: 255 }, { id: :z, v: 0 }
      ] } }
    ),
    Case.new(
      rule: :R6, title: "a decimal literal with a leading zero is a parse error",
      rules: "relation a(x: integer).\na(x: 017).\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R6, title: "a literal of 2^64 is a parse error",
      rules: "relation a(x: integer).\na(x: 18446744073709551616).\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R6, title: "a minus separated from its literal by a space is a parse error",
      rules: "relation a(x: integer).\na(x: - 5).\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R6, title: "a literal followed by a letter is a parse error",
      rules: "relation a(x: integer).\na(x: 0x1g).\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R6, title: "an octal literal with the digit 8 is a parse error",
      rules: "relation a(x: integer).\na(x: 0o8).\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R6, title: "a prefix without digits is a parse error",
      rules: "relation a(x: integer).\na(x: 0x).\n",
      expect: { error: :ParseError, stage: :program }
    ),

    Case.new(
      rule: :R7, title: "reserved words and digits are valid in symbols",
      rules: <<~'DL',
        relation a(x: symbol).
        a(x: :mod_2).
        a(x: :if).
      DL
      expect: { rows: { a: [{ x: :if }, { x: :mod_2 }] } }
    ),
    Case.new(
      rule: :R7, title: "a colon followed by a space is no symbol",
      rules: "relation a(x: symbol).\na(x: : x).\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R7, title: "a symbol holds letters of either case, digits and underscores",
      rules: <<~'DL',
        relation a(x: symbol).
        a(x: :hasOwnProperty).
        a(x: :Has).
        a(x: :X).
        a(x: :Z_9a).
      DL
      expect: { rows: { a: [{ x: :Has }, { x: :X }, { x: :Z_9a }, { x: :hasOwnProperty }] } }
    ),
    Case.new(
      rule: :R7, title: "a symbol cannot start with a digit",
      rules: "relation a(x: symbol).\na(x: :9a).\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R7, title: "a symbol cannot start with an underscore",
      rules: "relation a(x: symbol).\na(x: :_a).\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R7, title: "a mixed-case symbol in a facts source",
      rules: "relation a(x: symbol, n: integer).\n",
      facts: ["a(x: :valueOf, n: 1).\na(x: :ToString, n: 2).\n"],
      expect: { rows: { a: [{ x: :ToString, n: 2 }, { x: :valueOf, n: 1 }] } }
    ),
    Case.new(
      rule: :R7, title: "a symbol differing only in case from a domain value dangles",
      rules: <<~'DL',
        relation member(name: symbol).
        relation use(m: member).
        member(name: :hasOwnProperty).
        use(m: :HasOwnProperty).
      DL
      expect: { findings: [{ dangling: [:use, { m: :HasOwnProperty }], columns: [:m], target: :member }] }
    ),
    Case.new(
      rule: :R7, title: "an upper-case letter outside a symbol still starts no token",
      rules: "relation a(x: symbol).\na(x: X) if a(x: X).\n",
      expect: { error: :ParseError, stage: :program }
    ),

    Case.new(
      rule: :R8, title: "the five escapes of a string",
      rules: <<~'DL',
        relation a(x: string).
        a(x: "q\"b\\n\n\t\r").
      DL
      expect: { rows: { a: [{ x: "q\"b\\n\n\t\r" }] } }
    ),
    Case.new(
      rule: :R8, title: "any other escape is a parse error",
      rules: "relation a(x: string).\na(x: \"\\x41\").\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R8, title: "a raw line feed inside a string is a parse error",
      rules: "relation a(x: string).\na(x: \"line\nbreak\").\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R8, title: "an unterminated string is a parse error",
      rules: "relation a(x: string).\na(x: \"open).\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R8, title: "a raw control character in a string is a parse error",
      rules: "relation a(x: string).\na(x: \"\e[2J\").\n",
      expect: { error: :ParseError, stage: :program }
    ),
    Case.new(
      rule: :R8, title: "a raw tab in a string stands for itself",
      rules: "relation a(x: string).\na(x: \"a\tb\").\n",
      expect: { rows: { a: [{ x: "a\tb" }] } }
    ),
    Case.new(
      rule: :R8, title: "adjacent string literals are joined across whitespace and comments",
      rules: <<~'DL',
        relation a(x: string).
        a(x: "abc" # first part
             "def"
             "ghi").
      DL
      expect: { rows: { a: [{ x: "abcdefghi" }] } }
    ),
    Case.new(
      rule: :R8, title: "a string of exactly 65,536 bytes is accepted",
      rules: "relation a(x: string).\na(x: \"#{"\u00e9" * 32_768}\").\n",
      expect: { rows: { a: [{ x: "\u00e9" * 32_768 }] } }
    ),
    Case.new(
      rule: :R8, title: "joined literals over 65,536 bytes are a limit error",
      rules: "relation a(x: string).\na(x: \"#{'y' * 40_000}\" \"#{'y' * 30_000}\").\n",
      expect: { error: :LimitError, stage: :program }
    ),
    Case.new(
      rule: :R8, title: "a text block is raw and loses its closing line's indentation",
      rules: <<~'DL',
        relation a(x: string).
        a(x: """
            Say "hi", run `ls C:\tmp\n` # not a comment
              indented ""
            last
            """).
      DL
      expect: { rows: { a: [{ x: "Say \"hi\", run `ls C:\\tmp\\n` # not a comment\n  indented \"\"\nlast" }] } }
    ),
    Case.new(
      rule: :R8, title: "blank body lines are empty and an empty last line ends the value with a line feed",
      rules: "relation a(x: string).\na(x: \"\"\"  \n  a\n\n\t\t\n      \n  b\n\n  \"\"\").\n",
      expect: { rows: { a: [{ x: "a\n\n\n\nb\n" }] } }
    ),
    Case.new(
      rule: :R8, title: "a closing quote at the line's start keeps every line's indentation",
      rules: "relation a(x: string).\na(x: \"\"\"\n  a\n\tb\n\"\"\").\n",
      expect: { rows: { a: [{ x: "  a\n\tb" }] } }
    ),
    Case.new(
      rule: :R8, title: "a text block with no body is the empty string",
      rules: "relation a(x: string).\na(x: \"\"\"\n    \"\"\").\n",
      expect: { rows: { a: [{ x: "" }] } }
    ),
    Case.new(
      rule: :R8, title: "a tab indentation removes tabs and keeps tabs after it",
      rules: "relation a(x: string).\na(x: \"\"\"\n\t\tx\ty\n\t\t\tz\n\t\t\"\"\").\n",
      expect: { rows: { a: [{ x: "x\ty\n\tz" }] } }
    ),
    Case.new(
      rule: :R8, title: "a CRLF source gives the same text block as an LF one",
      rules: "relation a(x: string).\r\na(x: \"\"\"\r\n  one\r\n\r\n  two\r\n  \"\"\").\r\n",
      expect: { rows: { a: [{ x: "one\n\ntwo" }] } }
    ),
    Case.new(
      rule: :R8, title: "a carriage return not before a line feed stays in a text block",
      rules: "relation a(x: string).\na(x: \"\"\"\n  a\rb\n  \"\"\").\n",
      expect: { rows: { a: [{ x: "a\rb" }] } }
    ),
    Case.new(
      rule: :R8, title: "text blocks join with quoted literals across whitespace and comments",
      rules: <<~'DL',
        relation a(x: string).
        a(x: "<" """
          one
          """ # between
          """
          two
          """ "\"\"\">").
      DL
      expect: { rows: { a: [{ x: "<onetwo\"\"\">" }] } }
    ),
    Case.new(
      rule: :R8, title: "a text block reads the same in a facts source",
      rules: "relation a(k: symbol, x: string).\n",
      facts: ["a(k: :one, x: \"\"\"\n    line \\ one\n    \"\"\").\na(k: :two, x: \"two\").\n"],
      expect: { rows: { a: [{ k: :one, x: "line \\ one" }, { k: :two, x: "two" }] } }
    ),
    Case.new(
      rule: :R8, title: "a line indented less than the closing quote is a parse error at the first difference",
      rules: "relation a(x: string).\na(x: \"\"\"\n    ok\n  short\n    \"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [4, 3] }
    ),
    Case.new(
      rule: :R8, title: "spaces do not match a tab indentation",
      rules: "relation a(x: string).\na(x: \"\"\"\n\tok\n    spaces\n\t\"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [4, 1] }
    ),
    Case.new(
      rule: :R8, title: "mixed indentation must match the closing line character by character",
      rules: "relation a(x: string).\na(x: \"\"\"\n \tok\n\t x\n \t\"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [4, 1] }
    ),
    Case.new(
      rule: :R8, title: "text after an opening triple quote is a parse error at that text",
      rules: "relation a(x: string).\na(x: \"\"\"  one\n  \"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [2, 11] }
    ),
    Case.new(
      rule: :R8, title: "a triple quote inside a body line is a parse error at that quote",
      rules: "relation a(x: string).\na(x: \"\"\"\n  say \"\"\" no\n  \"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [3, 7] }
    ),
    Case.new(
      rule: :R8, title: "a text block without its closing triple quote is a parse error at the opening one",
      rules: "relation a(x: string).\na(x: \"\"\"\n  open).\n",
      expect: { error: :ParseError, stage: :program, at: [2, 6] }
    ),
    Case.new(
      rule: :R8, title: "a text block opened at the end of the source is a parse error at its opening quote",
      rules: "relation a(x: string).\na(x: \"\"\"  ",
      expect: { error: :ParseError, stage: :program, at: [2, 6] }
    ),
    Case.new(
      rule: :R8, title: "a triple quote that starts a literal always opens a text block",
      rules: "relation a(x: string).\na(x: \"\"\"x\").\n",
      expect: { error: :ParseError, stage: :program, at: [2, 9] }
    ),
    Case.new(
      rule: :R8, title: "a closing line may end the source without a line feed",
      rules: "relation a(x: string).\na(x: \"\"\"\n  b\n  \"\"\").",
      expect: { rows: { a: [{ x: "b" }] } }
    ),
    Case.new(
      rule: :R8, title: "a second text block may open on a closing line",
      rules: "relation a(x: string).\na(x: \"\"\"\n  a\n  \"\"\" \"\"\"\n  b\n  \"\"\").\n",
      expect: { rows: { a: [{ x: "ab" }] } }
    ),
    Case.new(
      rule: :R8, title: "the first triple quote of the closing line closes the block",
      rules: "relation a(x: string).\na(x: \"\"\"\n  a\n  \"\"\"\"x\").\n",
      expect: { rows: { a: [{ x: "ax" }] } }
    ),
    Case.new(
      rule: :R8, title: "a raw control character in a text block is a parse error at that character",
      rules: "relation a(x: string).\na(x: \"\"\"\n  ok\n  \u00e9\e[2J\n  \"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [4, 4] }
    ),
    Case.new(
      rule: :R8, title: "tokens after a text block are located on its closing line",
      rules: "relation a(x: string).\na(x: \"\"\"\n    \u00e9\n    \"\"\" x).\n",
      expect: { error: :ParseError, stage: :program, at: [4, 9] }
    ),
    Case.new(
      rule: :R8, title: "the 65,536-byte limit counts a text block after its indentation is removed",
      rules: "relation a(x: string).\na(x: \"\"\"\n        #{'y' * 65_536}\n        \"\"\").\n",
      expect: { rows: { a: [{ x: "y" * 65_536 }] } }
    ),
    Case.new(
      rule: :R8, title: "the line feeds between a text block's lines count toward the limit",
      rules: "relation a(x: string).\na(x: \"\"\"\n#{'y' * 32_768}\n#{'y' * 32_768}\n\"\"\").\n",
      expect: { error: :LimitError, stage: :program }
    ),
    Case.new(
      rule: :R8, title: "a folded block joins its lines by single spaces, a quote, a backslash and a hash standing for themselves",
      rules: <<~'DL',
        relation a(x: string).
        a(x: """>
            Copy the "old" file # first,
            then run the tool
            with \ as its separator.
            """).
      DL
      expect: { rows: { a: [{ x: "Copy the \"old\" file # first, then run the tool with \\ as its separator." }] } }
    ),
    Case.new(
      rule: :R8, title: "a folded block trims further indentation and trailing spaces and tabs and keeps inner runs of spaces",
      rules: "relation a(x: string).\na(x: \"\"\">\n  one  two \t\n      three\t \n  \"\"\").\n",
      expect: { rows: { a: [{ x: "one  two three" }] } }
    ),
    Case.new(
      rule: :R8, title: "a folded block in a CRLF source keeps an inner tab and carriage return and trims a trailing one",
      rules: "relation a(x: string).\r\na(x: \"\"\">\r\n\tone\t\rtwo\r\n\tthree\r\r\n\tfour\r\n\t\"\"\").\r\n",
      expect: { rows: { a: [{ x: "one\t\rtwo three four" }] } }
    ),
    Case.new(
      rule: :R8, title: "a folded block with no body is the empty string",
      rules: "relation a(x: string).\na(x: \"\"\">\n    \"\"\").\n",
      expect: { rows: { a: [{ x: "" }] } }
    ),
    Case.new(
      rule: :R8, title: "an empty line in a folded block is a parse error at its column 1",
      rules: "relation a(x: string).\na(x: \"\"\">\n  one\n\n  two\n  \"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [4, 1] }
    ),
    Case.new(
      rule: :R8, title: "a line of spaces only in a folded block is a parse error at its column 1",
      rules: "relation a(x: string).\na(x: \"\"\">\n  one\n     \n  two\n  \"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [4, 1] }
    ),
    Case.new(
      rule: :R8, title: "a folded line whose rest after the indentation is whitespace is a parse error at its column 1",
      rules: "relation a(x: string).\na(x: \"\"\">\n  one\n  \r \t\n  two\n  \"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [4, 1] }
    ),
    Case.new(
      rule: :R8, title: "an empty line just before a folded block's closing line is a parse error at its column 1",
      rules: "relation a(x: string).\na(x: \"\"\">\n  one\n\n  \"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [4, 1] }
    ),
    Case.new(
      rule: :R8, title: "a folded block of one line is that line trimmed",
      rules: "relation a(x: string).\na(x: \"\"\">  \t\n     one line \n   \"\"\").\n",
      expect: { rows: { a: [{ x: "one line" }] } }
    ),
    Case.new(
      rule: :R8, title: "text after the opening of a folded block is a parse error at that text",
      rules: "relation a(x: string).\na(x: \"\"\">  one\n  \"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [2, 12] }
    ),
    Case.new(
      rule: :R8, title: "a fold marker apart from its triple quote is text after the opening",
      rules: "relation a(x: string).\na(x: \"\"\" >\n  one\n  \"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [2, 10] }
    ),
    Case.new(
      rule: :R8, title: "a folded line indented less than the closing quote is a parse error at the first difference",
      rules: "relation a(x: string).\na(x: \"\"\">\n    ok\n  short\n    \"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [4, 3] }
    ),
    Case.new(
      rule: :R8, title: "a folded block checks the indentation before trimming, so spaces do not match a tab",
      rules: "relation a(x: string).\na(x: \"\"\">\n\tok\n    spaces\n\t\"\"\").\n",
      expect: { error: :ParseError, stage: :program, at: [4, 1] }
    ),
    Case.new(
      rule: :R8, title: "a folded block joins with a quoted literal and a raw text block",
      rules: <<~'DL',
        relation a(x: string).
        a(x: "<" """>
          one
          two
          """ # between
          """
          three
          four
          """ ">").
      DL
      expect: { rows: { a: [{ x: "<one twothree\nfour>" }] } }
    ),
    Case.new(
      rule: :R8, title: "a folded block reads the same in a facts source and in an edit from text",
      rules: "relation a(k: symbol, x: string).\n",
      facts: ["a(k: :one, x: \"\"\">\n    line \\ one\n    goes on\n    \"\"\").\n"],
      edits: [[:with, { text: "a(k: :two, x: \"\"\">\n  b\n    c\n  \"\"\").\n" }]],
      expect: { rows: { a: [{ k: :one, x: "line \\ one goes on" }, { k: :two, x: "b c" }] } }
    ),
    Case.new(
      rule: :R8, title: "an empty line in a folded block of an edit from text is a parse error at its column 1",
      rules: "relation a(k: symbol, x: string).\n",
      edits: [[:with, { text: "a(k: :two, x: \"\"\">\n  b\n\n  c\n  \"\"\").\n", name: "notes" }]],
      expect: { error: :ParseError, stage: :edit, at: [3, 1] }
    ),
    Case.new(
      rule: :R8, title: "the 65,536-byte limit counts a folded block after folding",
      rules: "relation a(x: string).\na(x: \"\"\">\n    #{'y' * 32_767}  \n    #{'y' * 32_768}\n    \"\"\").\n",
      expect: { rows: { a: [{ x: "#{'y' * 32_767} #{'y' * 32_768}" }] } }
    ),
    Case.new(
      rule: :R8, title: "a folded block over 65,536 bytes after folding is a limit error",
      rules: "relation a(x: string).\na(x: \"\"\">\n#{'y' * 32_768}\n#{'y' * 32_768}\n\"\"\").\n",
      expect: { error: :LimitError, stage: :program }
    ),
    Case.new(
      rule: :R8, title: "the 65,536-byte limit counts a folded block joined with a quoted literal",
      rules: "relation a(x: string).\na(x: \"\"\">\n  #{'y' * 32_764}\n  #{'y' * 32_765}\n  \"\"\" \"1234567\").\n",
      expect: { error: :LimitError, stage: :program }
    ),
    Case.new(
      rule: :R8, title: "a folded value dumps as a quoted string",
      rules: "relation a(x: string).\na(x: \"\"\">\n  a\t\"b\"\rc\n  \\ d\n  \"\"\").\n",
      expect: { dump: { relation: :a, text: "a(x: \"a\\t\\\"b\\\"\\rc \\\\ d\").\n" } }
    ),

    Case.new(
      rule: :R9, title: "two dots form one token between interval bounds",
      rules: "relation a(x: 0..7).\na(x: 7).\n",
      expect: { rows: { a: [{ x: 7 }] } }
    ),
    Case.new(
      rule: :R9, title: "a statement without its period is a parse error at the next token",
      rules: "relation a(x: integer)\na(x: 1).\n",
      expect: { error: :ParseError, stage: :program, at: [2, 1] }
    ),
    Case.new(
      rule: :R9, title: "a block ends with its brace, so a period after it is a parse error",
      rules: <<~'DL',
        relation a(x: symbol).
        relation b(x: a, y: integer).
        a(x: :k) {
          b(y: 1).
        }.
      DL
      expect: { error: :ParseError, stage: :program, at: [5, 2] }
    ),

    Case.new(
      rule: :R10, title: "an integer and a string of its digits are different values",
      rules: <<~'DL',
        relation a(x: string).
        a(x: "1").
        a(x: 1).
      DL
      expect: { findings: [{ misfit: [:a, { x: 1 }], column: :x, at: [3, 1] }] }
    ),
    Case.new(
      rule: :R10, title: "a symbol and a string of its name are different values",
      rules: <<~'DL',
        relation b(x: symbol).
        b(x: :a).
        b(x: "a").
      DL
      expect: { findings: [{ misfit: [:b, { x: "a" }], column: :x, at: [3, 1] }] }
    ),

    Case.new(
      rule: :R11, title: "symbols differing in case order by code point",
      rules: <<~'DL',
        relation a(x: symbol).
        a(x: :hasownproperty).
        a(x: :has_own_property).
        a(x: :hasOwnProperty).
        a(x: :Has).
      DL
      expect: { rows: { a: [{ x: :Has }, { x: :hasOwnProperty }, { x: :has_own_property },
                            { x: :hasownproperty }] } }
    ),
    Case.new(
      rule: :R11, title: "rows order by their columns in declaration order",
      rules: <<~'DL',
        relation r(k: string, n: integer).
        r(k: "b", n: 1).
        r(k: "a", n: 10).
        r(k: "a", n: 9).
        r(k: "ab", n: 0).
        r(k: "", n: 5).
        r(k: "B", n: -3).
      DL
      expect: { rows: { r: [
        { k: "", n: 5 }, { k: "B", n: -3 }, { k: "a", n: 9 },
        { k: "a", n: 10 }, { k: "ab", n: 0 }, { k: "b", n: 1 }
      ] } }
    ),
    Case.new(
      rule: :R11, title: "symbols order by the code points of their names",
      rules: <<~'DL',
        relation s(x: symbol).
        s(x: :b).
        s(x: :ab).
        s(x: :a_b).
        s(x: :a).
      DL
      expect: { rows: { s: [{ x: :a }, { x: :a_b }, { x: :ab }, { x: :b }] } }
    ),
    Case.new(
      rule: :R11, title: "across base types an integer precedes a symbol and a symbol a string",
      rules: <<~'DL',
        relation m(x: integer) lone.
        m(x: "s").
        m(x: :y).
        m(x: 2).
      DL
      expect: { findings: [
        { duplicate: :m, key: {}, rows: [[:m, { x: 2 }], [:m, { x: :y }], [:m, { x: "s" }]],
          at: [1, 1] },
        { misfit: [:m, { x: "s" }], column: :x, at: [2, 1] },
        { misfit: [:m, { x: :y }], column: :x, at: [3, 1] }
      ] }
    )
  ].freeze
end
