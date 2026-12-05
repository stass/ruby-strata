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

* [Medium] **The edit-equals-rebuild property's programs are narrow.**
  The generator writes no domain columns, no division that can fail, no
  `some` or `one` clauses and checks under no small limits, so the
  property would not see a reused node whose evaluation came to touch
  state outside what a check result keeps (docs/design.md section 6.2).
  Extend the generator, or add a property comparing edited and fresh
  checks under random small limits, LimitError message and location
  included. Component: `test/program_generator.rb`,
  `test/test_strata_edit.rb`.
* [Low] **Reused rows are copied.** A check copies each reused node's
  rows into new tables; on a 2,000-fact, 65-rule program a check reusing
  every node takes about 10 ms of the 16 ms an edit and its check take.
  Sharing a reused relation's frozen table (rows, membership and
  indexes) would remove the copy; measure first. Component:
  `lib/strata/evaluator.rb`, `lib/strata/store.rb`.

## Planned features

* [Low] **`program.database(rows:)` is in design section 5.1's table but
  not built, and nothing specifies it.** The owner decides: drop it from
  the table, since `program.database(...).with(*rows)` already states rows
  built in Ruby (located at the call, R51), or define it in LANGUAGE.md
  (where its rows are located, whether a row given twice is a `Restated`
  finding as Decision 6 says or a `RowError` as `with` says, and which
  error a relation the rules state raises). Recommended: drop it.
  Component: `lib/strata/database.rb`, docs/design.md section 5.1.
* [Low] **Query tables are built per query.** `Model#query` copies the
  model's rows of every relation it reads into fresh Tables, and their
  indexes, on each call: about 7 ms a query over a 2,500-row relation,
  0.12 ms over a one-row one. A loader asking many point queries of a
  large relation pays it each time; keeping frozen tables with eagerly
  built indexes on the model would remove it. Measure a loader first.
  Component: `lib/strata/query.rb`, `lib/strata/database.rb`.
* [Low] **Fact parsing speed.** Parsing facts takes about 120
  microseconds a fact, 1.5-2.3 s for 12,200 facts, the bottleneck for
  large tables. Measure before and after on a synthetic table of about
  12,000 facts. Component: `lib/strata/lexer.rb`, `lib/strata/parser.rb`.
* [Low] **Release readiness**, when the owner wants it: README with
  worked examples, the gemspec's metadata (homepage; whether the name
  `strata` is free on rubygems.org), a `strata` command (design section
  10: check files, answer a query from the shell). Component:
  `strata.gemspec`, `README.md`, a new `exe/strata`.
