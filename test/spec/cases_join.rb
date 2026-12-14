# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Spec cases for LANGUAGE.md section 19, the join aggregate (R65), and
# for what it changes in the rules of names, aggregates and order (R4,
# R41, R42, R43, R46).

require_relative "case"

module StrataSpec
  # Two parts whose texts, joined, are 65,535 bytes: with a separator of
  # two bytes the result is one byte over the limit.
  SHORT_PART = "x" * 32_767
  LONG_PART = "y" * 32_768

  # Teams and their members, stated out of R11 order, with names that
  # differ only in case; blue has no member.
  TEAMS = <<~'DL'
    relation team(name: symbol).
    relation member(team: symbol, who: symbol).
    relation roster(team: symbol, names: string).
    team(name: :red).
    team(name: :blue).
    member(team: :red, who: :bob).
    member(team: :red, who: :Bob).
    member(team: :red, who: :al).
    member(team: :red, who: :Al).
  DL

  # A rule over a string relation a, at line 3, for the parse errors.
  def self.joining(rule) = "relation a(w: string).\nrelation h(s: string).\n#{rule}\n"

  JOIN_CASES = [
    Case.new(
      rule: :R65, title: "join gives the names of symbols in R11 order with the separator between, for each shared value",
      rules: "#{TEAMS}roster(team:, names:) if team(name: team), names = join(w, \", \") { member(team:, who: w) }.\n",
      expect: { rows: { roster: [{ team: :blue, names: "" }, { team: :red, names: "Al, Bob, al, bob" }] } }
    ),
    Case.new(
      rule: :R65, title: "join orders strings by code points, a proper prefix first and a character beyond ASCII last",
      rules: "relation word(w: string).\nrelation joined(s: string).\n" \
             "word(w: \"b\").\nword(w: \"\u00e9\").\nword(w: \"ab\").\nword(w: \"Z\").\nword(w: \"a\").\n" \
             "joined(s:) if s = join(w, \" | \") { word(w:) }.\n",
      expect: { rows: { joined: [{ s: "Z | a | ab | b | \u00e9" }] } }
    ),
    Case.new(
      rule: :R65, title: "join orders quoted strings by their quoted text",
      rules: <<~'DL',
        relation literal(q: string).
        relation joined(s: string).
        literal(q: "\"a\"").
        literal(q: "\"a b\"").
        joined(s:) if s = join(q, " | ") { literal(q:) }.
      DL
      expect: { rows: { joined: [{ s: '"a b" | "a"' }] } }
    ),
    Case.new(
      rule: :R65, title: "join over one solution is that value's text with no separator",
      rules: <<~'DL',
        relation word(w: string).
        relation joined(s: string).
        word(w: "only").
        joined(s:) if s = join(w, ", ") { word(w:) }.
      DL
      expect: { rows: { joined: [{ s: "only" }] } }
    ),
    Case.new(
      rule: :R65, title: "join over no solutions gives the empty string and a row",
      rules: <<~'DL',
        relation word(w: string).
        relation joined(s: string).
        joined(s:) if s = join(w, ", ") { word(w:) }.
      DL
      expect: { rows: { joined: [{ s: "" }] } }
    ),
    Case.new(
      rule: :R65, title: "join with an empty separator concatenates in order",
      rules: <<~'DL',
        relation word(w: string).
        relation joined(s: string).
        word(w: "c").
        word(w: "a").
        word(w: "b").
        joined(s:) if s = join(w, "") { word(w:) }.
      DL
      expect: { rows: { joined: [{ s: "abc" }] } }
    ),
    Case.new(
      rule: :R65, title: "join puts an empty string first, before its separator",
      rules: <<~'DL',
        relation word(w: string).
        relation joined(s: string).
        word(w: "y").
        word(w: "").
        word(w: "x").
        joined(s:) if s = join(w, ",") { word(w:) }.
      DL
      expect: { rows: { joined: [{ s: ",x,y" }] } }
    ),
    Case.new(
      rule: :R65, title: "join gives a value once for each solution that reaches it",
      rules: <<~'DL',
        relation tag(item: integer, name: symbol).
        relation joined(s: string).
        tag(item: 1, name: :b).
        tag(item: 2, name: :a).
        tag(item: 3, name: :b).
        joined(s:) if s = join(n, "+") { tag(name: n) }.
      DL
      expect: { rows: { joined: [{ s: "a+b+b" }] } }
    ),
    Case.new(
      rule: :R65, title: "a join whose variable an atom binds tests that it equals the result",
      rules: <<~'DL',
        relation member(team: symbol, who: symbol).
        relation expected(team: symbol, names: string).
        relation ok(team: symbol).
        member(team: :red, who: :b).
        member(team: :red, who: :a).
        member(team: :blue, who: :y).
        expected(team: :red, names: "a, b").
        expected(team: :blue, names: "x").
        ok(team:) if expected(team:, names:), names = join(w, ", ") { member(team:, who: w) }.
      DL
      expect: { rows: { ok: [{ team: :red }] } }
    ),
    Case.new(
      rule: :R65, title: "a join in a constraint gives the result among the bindings",
      rules: <<~'DL',
        relation team(name: symbol).
        relation member(team: symbol, who: symbol).
        team(name: :red).
        team(name: :blue).
        member(team: :red, who: :bo).
        member(team: :red, who: :al).
        member(team: :blue, who: :x).
        forbid crowded if team(name: t), s = join(w, ", ") { member(team: t, who: w) }, length(s) > 4.
      DL
      expect: { findings: [{ violation: :crowded, bindings: { t: :red, s: "al, bo" }, rows: [[:team, { name: :red }]] }] }
    ),
    Case.new(
      rule: :R65, title: "a join in a query gives the result as an answer",
      rules: <<~'DL',
        relation member(team: symbol, who: symbol).
        member(team: :red, who: :bo).
        member(team: :red, who: :al).
        member(team: :blue, who: :x).
      DL
      query: { text: 's = join(w, " ") { member(team: t, who: w) }', bindings: { t: :red } },
      expect: { answers: [{ s: "al bo" }] }
    ),
    Case.new(
      rule: :R65, title: "a separator holding a quote and a backslash stands for itself",
      rules: <<~'DL',
        relation word(w: string).
        relation joined(s: string).
        word(w: "y").
        word(w: "x").
        joined(s:) if s = join(w, "\"\\") { word(w:) }.
      DL
      expect: { rows: { joined: [{ s: "x\"\\y" }] } }
    ),
    Case.new(
      rule: :R65, title: "a separator may be a folded text block",
      rules: <<~'DL',
        relation word(w: string).
        relation joined(s: string).
        word(w: "y").
        word(w: "x").
        joined(s:) if s = join(w, """>
            ;
            or
            """) { word(w:) }.
      DL
      expect: { rows: { joined: [{ s: "x; ory" }] } }
    ),
    Case.new(
      rule: :R65, title: "a join of exactly 65,536 bytes, its separator counted, is derived",
      rules: "relation part(w: string).\nrelation n(len: integer).\n" \
             "part(w: \"#{'y' * 32_767}\").\npart(w: \"#{SHORT_PART}\").\n" \
             "n(len: length(s)) if s = join(w, \", \") { part(w:) }.\n",
      expect: { rows: { n: [{ len: 65_536 }] } }
    ),
    Case.new(
      rule: :R65, title: "a join over 65,536 bytes fails with the size counting a separator beyond ASCII in bytes",
      rules: "relation part(w: string).\nrelation n(len: integer).\n" \
             "part(w: \"#{LONG_PART}\").\npart(w: \"#{SHORT_PART}\").\n" \
             "n(len: length(s)) if s = join(w, \"\u00e9\") { part(w:) }.\n",
      expect: { findings: [{ failure: :join, operands: [65_537], at: [5, 1] }] }
    ),
    Case.new(
      rule: :R65, title: "a failing join before a false literal drops the binding without a finding",
      rules: "relation flag(on: integer).\nrelation part(w: string).\nrelation n(len: integer).\n" \
             "flag(on: 0).\npart(w: \"#{LONG_PART}\").\npart(w: \"#{SHORT_PART}\").\n" \
             "n(len: length(s)) if flag(on:), s = join(w, \"\u00e9\") { part(w:) }, on = 1.\n",
      expect: { rows: { n: [] } }
    ),
    Case.new(
      rule: :R41, title: "a join separator that is a variable is a parse error at it",
      rules: joining("h(s:) if s = join(w, sep) { a(w:) }."),
      expect: { error: :ParseError, stage: :program, at: [3, 22] }
    ),
    Case.new(
      rule: :R41, title: "a join separator that is an integer is a parse error at it",
      rules: joining("h(s:) if s = join(w, 1) { a(w:) }."),
      expect: { error: :ParseError, stage: :program, at: [3, 22] }
    ),
    Case.new(
      rule: :R41, title: "a join separator that is a symbol is a parse error at it",
      rules: joining("h(s:) if s = join(w, :a) { a(w:) }."),
      expect: { error: :ParseError, stage: :program, at: [3, 22] }
    ),
    Case.new(
      rule: :R41, title: "a join separator that is an expression is a parse error at it",
      rules: joining("h(s:) if s = join(w, cat(\",\", \" \")) { a(w:) }."),
      expect: { error: :ParseError, stage: :program, at: [3, 22] }
    ),
    Case.new(
      rule: :R41, title: "a join without braces is a parse error",
      rules: joining("h(s:) if s = join(w, \", \")."),
      expect: { error: :ParseError, stage: :program, at: [3, 27] }
    ),
    Case.new(
      rule: :R41, title: "a join in a head is a parse error at its brace",
      rules: joining("h(s: join(w, \",\") { a(w:) }) if a(w: s)."),
      expect: { error: :ParseError, stage: :program, at: [3, 19] }
    ),
    Case.new(
      rule: :R41, title: "a join inside an expression is a parse error at its brace",
      rules: joining("h(s:) if s = cat(join(w, \",\") { a(w:) }, \"x\")."),
      expect: { error: :ParseError, stage: :program, at: [3, 31] }
    ),
    Case.new(
      rule: :R41, title: "a join inside another aggregate's braces is a parse error at its brace",
      rules: joining("h(s:) if a(w: s), n = count { a(w: v), t = join(w, \",\") { a(w:) } }, n > 0."),
      expect: { error: :ParseError, stage: :program, at: [3, 57] }
    ),
    Case.new(
      rule: :R43, title: "a join of an integer variable is a program error",
      rules: <<~'DL',
        relation a(n: integer).
        relation h(s: string).
        h(s:) if s = join(n, ",") { a(n:) }.
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R42, title: "a join variable that also occurs outside the braces is a program error",
      rules: joining("h(s:) if a(w:), s = join(w, \",\") { a(w:) }."),
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R42, title: "a join variable no positive atom inside binds is a program error",
      rules: joining("h(s:) if s = join(w, \",\") { a(w: x), w = x }."),
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R30, title: "a join binding a variable of another base type is a program error",
      rules: <<~'DL',
        relation a(w: string).
        relation h(n: integer).
        h(n:) if n = join(w, ",") { a(w:) }.
      DL
      expect: { error: :ProgramError, stage: :program }
    ),
    Case.new(
      rule: :R4, title: "a relation, a column and a variable may be named join",
      rules: <<~'DL',
        relation join(join: string).
        relation out(s: string).
        join(join: "b").
        join(join: "a").
        out(s: join) if join = join(w, "-") { join(join: w) }.
      DL
      expect: { rows: { out: [{ s: "a-b" }] } }
    ),
    Case.new(
      rule: :R46, title: "a join gives the same rows with its facts and braces in one order",
      rules: <<~'DL',
        relation member(team: symbol, who: symbol).
        relation on(who: symbol).
        relation roster(names: string).
        member(team: :red, who: :c).
        member(team: :red, who: :a).
        member(team: :red, who: :b).
        on(who: :c).
        on(who: :a).
        roster(names:) if names = join(w, ";") { member(team: :red, who: w), on(who: w) }.
      DL
      expect: { rows: { roster: [{ names: "a;c" }] } }
    ),
    Case.new(
      rule: :R46, title: "a join gives the same rows with its facts and braces in another order",
      rules: <<~'DL',
        relation member(team: symbol, who: symbol).
        relation on(who: symbol).
        relation roster(names: string).
        on(who: :a).
        on(who: :c).
        member(team: :red, who: :b).
        member(team: :red, who: :a).
        member(team: :red, who: :c).
        roster(names:) if names = join(w, ";") { on(who: w), member(team: :red, who: w) }.
      DL
      expect: { rows: { roster: [{ names: "a;c" }] } }
    )
  ].freeze
end
