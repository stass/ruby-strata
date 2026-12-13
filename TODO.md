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

* [Low] **Reused rows are copied.** A check copies each reused node's
  rows into new tables; on a 2,000-fact, 65-rule program a check reusing
  every node takes about 10 ms of the 16 ms an edit and its check take.
  Sharing a reused relation's frozen table (rows, membership and
  indexes) would remove the copy; measure first. Component:
  `lib/strata/evaluator.rb`, `lib/strata/store.rb`.

## Planned features

* [Low] **Query tables are built per query.** `Model#query` copies the
  model's rows of every relation it reads into fresh Tables, and their
  indexes, on each call: about 7 ms a query over a 2,500-row relation,
  0.12 ms over a one-row one. A loader asking many point queries of a
  large relation pays it each time; keeping frozen tables with eagerly
  built indexes on the model would remove it. Measure a loader first.
  Component: `lib/strata/query.rb`, `lib/strata/database.rb`.

* [High] **References and known values.** The additions a second user
  needs before it can adopt Strata, designed in
  [docs/design-parents-and-symbols.md](docs/design-parents-and-symbols.md),
  are in, but for experiment E2 (its section 3.4): build the first
  user's tables with the constant checks of R30 and R62 and fix, or
  narrow the check for, each constant they refuse.
  Component: `lib/strata/checker.rb`.

* [High] **Follow-ups from a second user's converted tables.** Three
  packages, each designed and none built. A `some` or `one` key ranges
  over the combinations every reference on its columns or a subset of
  them admits, which ends the `Missing` findings no row can answer when
  a column's domain is narrower than its parent, and a parent's matched
  columns must be a declared key of the parent
  ([docs/design-parents-and-symbols.md](docs/design-parents-and-symbols.md)
  sections 2.2 and 2.4, with experiment E3). `db.with(text:, name:)`
  reads an edit's rows from facts text and locates them there, and
  `join(w, sep) { ... }` folds text in R11 order
  ([docs/design-join-and-named-edits.md](docs/design-join-and-named-edits.md)).
  Component: `lib/strata/declarations.rb`, `lib/strata/evaluator.rb`;
  `lib/strata/database.rb`, `lib/strata/errors.rb`;
  `lib/strata/parser.rb`, `lib/strata/syntax.rb`,
  `lib/strata/checker.rb`, `lib/strata/plan.rb`.
