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
* [Medium] **Deep Ruby-built expressions overflow the printer.**
  `statements:` prints its tree before the parser checks R59's depth,
  and the expression printers (`Binary`, `Call`, `Neg`, `Paren` `#to_s`)
  recurse, so a generator's expression nested thousands deep raises
  `SystemStackError` instead of a located `LimitError`. A member of a
  kind the parser never builds recurses the same way when it nests a
  chain: a block given as a block's head, as a fact's atom or as an
  atom's relation prints through `to_s`, and `Statements.verify`
  compares it with the recursive `Syntax.bare`. Print iteratively, as
  docs/design-labels-blocks-and-text.md does for blocks, and check each
  member's kind as the printer meets it. Component:
  `lib/strata/syntax.rb`, `lib/strata/statements.rb`.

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

* [High] **Experiment E3 from a second user's converted tables.**
  Experiment E3 of
  [docs/design-parents-and-symbols.md](docs/design-parents-and-symbols.md)
  section 2.2, building the second user's programs under the parent-key
  rule, has not run; each refusal it finds is closed in the parent's
  declaration as the message advises: `one per ...` in place of an
  existing `some per ...` over those columns, else `lone per ...`.
  Component: `lib/strata/declarations.rb`.
