# TODO

Open work, by category. Each item has a severity and a component
pointer; a closed item is deleted. The work order and its reasons are in
[the origin brief](docs/handoff.md), sections 3 and 5.

## Major initiatives

* [High] **Simplify the evaluator to the threat model** (docs/handoff.md
  section 3; CLAUDE.md, "Threat model"). Part 3's `Budget` grew charging
  subtleties across three review rounds against hostile programs, which
  are out of scope: string hashing charges, index posting and
  construction charges, memo-key width charges, finding and
  constraint-combination memory charges. Delete them; keep a simple
  derived-rows cap and step count as runaway guards that name the rule
  or node that ran away, and the structural limits that protect Ruby
  (R59). Compile plan variants lazily, when a variant has work. Write the
  model in place, present tense, into LANGUAGE.md R46, R59 and R60 and
  docs/design.md sections 2 (goal 3), 7.4, 8 and 12 (Risks), and state
  the non-goal in the design and the README; delete or rewrite the spec
  cases that test the deleted charges. The owner accepted that whether a
  guard trips, and which rule it names, may depend on statement and
  literal order (deterministic run to run; the model and the findings
  never depend on order): R46 and R60 say so plainly. The third review
  round on part 3 (docs/reviews/part3-round3.md) is the record of why;
  its findings are resolved by this item, not by more accounting.
  Component: `lib/strata/{store,plan,evaluator,findings}.rb`,
  LANGUAGE.md, docs/design.md, `test/spec/`.

The handoff cites lispm-unkernel's files: its `docs/ruby-datalog.md` is
docs/design.md here and its `tools/lib/strata/LANGUAGE.md` is LANGUAGE.md.
That design's sections 1, 10 (E1) and 11 (migration) are folded into
section 1 here, the migration plan staying with lispm-unkernel; its
sections 12, 13 and 14 are sections 10, 11 and 12 here.

## Bugs and debts

The two Low items here are one work package (handoff section 5, item 4).

* [Low] The evaluator works out what each node reads separately from the
  program's dependency graph. Component: `lib/strata/evaluator.rb`,
  `lib/strata/program.rb`.
* [Low] `Limits` and `Model#rows` raise `ArgumentError` and `KeyError`
  for caller mistakes; they belong under `Strata::Error` (design section
  5.9). Component: `lib/strata/findings.rb`, `lib/strata/database.rb`.

## Planned features

* [High] **Part 4, the Ruby interface** (docs/design.md sections 5.1-5.8,
  6.2, 8): `db.with`, `db.without` and `db.replace` returning new
  databases; refused no-op edits (R55); sharing unchanged work after an
  edit (6.2: one graph, recompute only what an edit reaches; relic's reuse
  of earlier results is a reference); a database keeping its check
  result, and plans compiled once per program instead of on every check
  (a [Medium] debt on its own: design sections 6.2 and 8); row access
  (`db[:relation]`, `fetch` by key, Enumerators of `Data`); queries by pattern and by query string (R58); `Strata.dump`
  (R61); programs and facts from Ruby values (5.7) and the `statements:`
  argument. The spec runner then runs the 33 cases it skips
  (`test/test_strata_spec.rb`, `PART_FOUR`). Property test of design
  section 9: edit equals rebuild, with its seeded failure. This is what
  the first user needs before it vendors Strata (docs/handoff.md section
  6). Component: `lib/strata/database.rb`, new interface files.
* [Low] **Fact parsing speed.** Parsing facts takes about 120
  microseconds a fact, 1.5-2.3 s for 12,200 facts, the bottleneck for
  large tables. Measure before and after on a synthetic table of about
  12,000 facts. Component: `lib/strata/lexer.rb`, `lib/strata/parser.rb`.
* [Low] **Release readiness**, when the owner wants it: README with
  worked examples, the gemspec's metadata (homepage; whether the name
  `strata` is free on rubygems.org), a `strata` command (design section
  10: check files, answer a query from the shell). Component:
  `strata.gemspec`, `README.md`, a new `exe/strata`.
