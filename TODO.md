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
* [Low] **R52 leaves a tie across relations.** Two findings of the same
  kind, location and order key in different relations, such as one edit
  stating two rows of equal values in different relations that both
  dangle at the same position, are in an order that is deterministic
  but that R52 does not give. Name the relation as a tiebreak.
  Component: `lib/strata/evaluator.rb`, LANGUAGE.md R52.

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
  landing in its section 8 order. Remaining: parent clauses (R63) as a
  second source of references, beside domain columns (R13), with the
  public schema interface, whose package also
  extends the edit property of section 7 (`test/test_strata_edit.rb`,
  the stating scenarios) to additions reaching a relation with a parent;
  and experiment E2 (its section 3.4): build the first user's tables
  with the constant checks of R30 and R62 and fix, or narrow the check
  for, each constant they refuse. Each package brings its LANGUAGE.md
  rules, spec cases and design.md edits.
  Component: `lib/strata/parser.rb`, `lib/strata/declarations.rb`,
  `lib/strata/checker.rb`, `lib/strata/evaluator.rb`.
