# TODO

Open work, by category. Each item has a severity and a component
pointer; a closed item is deleted. The work order and its reasons are in
[the origin brief](docs/handoff.md), sections 3 and 5.

The handoff cites lispm-unkernel's files: its `docs/ruby-datalog.md` is
docs/design.md here and its `tools/lib/strata/LANGUAGE.md` is LANGUAGE.md.
That design's sections 1, 10 (E1) and 11 (migration) are folded into
section 1 here, the migration plan staying with lispm-unkernel; its
sections 12, 13 and 14 are sections 10, 11 and 12 here.

## Bugs and debts

* [Low] The evaluator works out what each node reads separately from the
  program's dependency graph. Component: `lib/strata/evaluator.rb`,
  `lib/strata/program.rb`.

## Planned features

* [High] **Part 4, the Ruby interface** (docs/design.md sections 5.1-5.8,
  6.2, 8): `db.with`, `db.without` and `db.replace` returning new
  databases; refused no-op edits (R55); sharing unchanged work after an
  edit (6.2: one graph, recompute only what an edit reaches; relic's reuse
  of earlier results is a reference); a row class checking its values
  when a row is built (design section 5.2, R56: `ValueError`, a frozen
  copy of a string, made as a plain `String` before `Strata::Value.check`
  judges it, so a `String` subclass's overrides decide nothing); queries by query string (R58), with the
  error and location of a query that crosses a limit of R60 decided in
  the reference (`Budget#crossed` in `lib/strata/store.rb` names only
  rules and constraints); `Strata.dump`
  (R61); programs and facts from Ruby values (5.7) and the `statements:`
  argument. The spec runner then runs the 33 cases it skips
  (`test/test_strata_spec.rb`, `PART_FOUR`). Property test of design
  section 9: edit equals rebuild, with its seeded failure. This is what
  the first user needs before it vendors Strata (docs/handoff.md section
  6). Component: `lib/strata/database.rb`, new interface files.
* [Low] **Indexed reads.** `rows`, `fetch` and `find` with a pattern
  scan the relation's rows, so a loader fetching each of n rows by its
  key takes time in n^2 (about 7 s for 12,000 rows, estimated). Index a
  relation by a pattern's columns on its first use when a loader needs
  it; measure first. Component: `lib/strata/reading.rb`.
* [Low] **Fact parsing speed.** Parsing facts takes about 120
  microseconds a fact, 1.5-2.3 s for 12,200 facts, the bottleneck for
  large tables. Measure before and after on a synthetic table of about
  12,000 facts. Component: `lib/strata/lexer.rb`, `lib/strata/parser.rb`.
* [Low] **Release readiness**, when the owner wants it: README with
  worked examples, the gemspec's metadata (homepage; whether the name
  `strata` is free on rubygems.org), a `strata` command (design section
  10: check files, answer a query from the shell). Component:
  `strata.gemspec`, `README.md`, a new `exe/strata`.
