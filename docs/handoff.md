# Handoff: Strata as an independent project

Strata is an in-process Ruby Datalog engine with typed relations, rows as
Ruby `Data`, immutable databases and structured findings. It was started
inside lispm-unkernel (`/Users/stas/projects/lispm-unkernel`) as
experiment E1, to replace awklog for that project's profile tables. It
now lives in a repository of its own, `/Users/stas/projects/strata`,
built by its own agents, and lispm-unkernel will consume it vendored at
a pinned commit, as it consumes awklog today.

This document is the brief for whoever builds it from here. Read it
whole, then the documents it names. Paths are absolute unless stated.

## 1. What exists

All of it is in lispm-unkernel. The landed parts are on branch
`claude-md`; part 3 is a commit on a worktree branch, not landed.

| Part | State | Where |
|---|---|---|
| Design | landed (898911d3, 12323ce3; later edits in 0674a24e, 97da57e6) | `docs/ruby-datalog.md`, 750 lines |
| 1. Language reference and spec cases | landed (e8196413) | `tools/lib/strata/LANGUAGE.md` (61 rules, R1-R61, plus "Decisions made here" 1-26); `tests/tools/strata/case.rb` (format) and `cases_*.rb` (about 265 hand-written cases); `tests/tools/test_strata_spec.rb` |
| 2. Front end: source to a checked, stratified Program | landed (0674a24e) | `tools/lib/strata.rb`, `tools/lib/strata/{errors,source,lexer,parser,syntax,declarations,checker,program}.rb`; `tests/tools/test_strata_front.rb` |
| 3. Evaluation and findings | done, **not landed**: commit 97da57e6 on branch `worktree-agent-a5173779811c0a62c` (based on 2bf9cb26) | adds `tools/lib/strata/{database,evaluator,plan,store,findings}.rb`, `tests/tools/test_strata_eval.rb`; edits the rest. `git show 97da57e6` |
| 4. The Ruby interface: edits, sharing after an edit, rows, queries | not started | design sections 5, 6.2, 8 |
| 5. Port lispm's `devices` table | not started; stays in lispm | design sections 10, 11 |
| 6. Port lispm's `layout` table and measure | not started; stays in lispm | design section 10 |

The code uses the Ruby standard library only and names nothing of
lispm's `LM` modules (part 2 has a test for that), so it lifts out
cleanly. Tests run with Minitest; the floor is Ruby 3.2 (`_1`, not `it`),
and every test so far also passes on Ruby 4.0.7.

Read, in order:

1. `docs/ruby-datalog.md`: the design. Sections 3 (the central
   construction), 5 (the Ruby interface), 7 (the engine), 9 (tests) and
   13 (the owner's decisions) matter most. Sections 1, 10 and 11 are
   about lispm's tables and the experiment.
2. `tools/lib/strata/LANGUAGE.md`: the specification. It wins where it
   and the design disagree; the design has been brought into line with
   it twice (0674a24e, 97da57e6).
3. The commit messages of e8196413, 0674a24e and 97da57e6: what each
   part decided, what its reviews found, and what it left.
4. The review outputs of part 3, in `/Volumes/Optaine/lispm/review/`:
   `aireview-strata3.txt`, `aireview-strata3-fixes.txt` and
   `aireview-strata3-fixes2.txt` (the last holds the open High
   findings of section 3).

## 2. Settled decisions

These are the owner's and stand unless the owner changes them
(design section 13, LANGUAGE.md "Decisions made here"):

* The name is **Strata**; files keep the `.dl` suffix.
* Strata is **its own language**, not compatible with awklog. Elegance
  and Ruby interop come before compatibility.
* Statements read `head if body.` and `forbid label if body.` (not `:-`):
  Ruby's modifier `if`, and `:-` would lex as the Ruby symbol `:-`.
* Values are written as Ruby literals; columns are always named;
  every relation is declared; the declaration is the schema, the row
  class and the loader's column list.
* Integers have magnitude below 2^64.
* A violation keeps the rows its `forbid` matched (`Violation#rows`).
* A fact stated twice is always a finding.
* A database is an immutable value; edits (`with`, `without`,
  `replace`) return new databases, and an edit that changes nothing is
  refused.
* At most 256 columns per declaration (R59, decision 25).
* Refused column names: Ruby's own `Data` methods by source location
  and owner, names beginning with `initialize`, and a closed list of
  implicit-conversion protocol names (R14; the list is in part 3).
* The owner accepted the agents' recommendations on every point raised
  so far.

**Licence:** project-owned, MIT. Every source file starts with
`SPDX-License-Identifier: MIT` and
`Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>`, and Ruby files
with `# frozen_string_literal: true`. Source files are ASCII-only;
Markdown prose is exempt.

**relic:** the owner's own Datalog engine, `~/relic` (C11, BSD-2-Clause,
same author). Borrow freely, design or technique; the code is C, so it
is rewritten in Ruby. Cite the relic spec or file a borrowed piece comes
from in the commit message. Part 3 took the semi-naive variants, round
0, skipping variants with nothing new, per-round insertion and
"each derivation once" from `specs/design-eval.md`, first-use indexes
per column set from `specs/design-storage.md`, and the join order from
`specs/design-planning.md`. Not yet read: `design-aggregates.md`,
`design-grouped-count.md`, the membership and dense-round specs,
`design-recursive-planning.md`; `design-magic.md` matters if queries
become a main use.

## 3. The threat model (decided)

Strata does **not** defend against hostile programs or hostile data. The
owner settled this on 2026-12-04. In lispm both the rules and the facts
are committed, reviewed project files (the facts are extracted from a
digest-pinned release archive or written by hand), and Strata runs only
at build and test time, never in a deployed runtime. Someone able to
commit a hostile `.dl` file could as easily commit hostile Ruby, so
resource accounting inside the engine buys no protection.

What the engine does instead:

* **Runaway guards, as mistake detectors.** A cap on derived rows and a
  step budget stop evaluation with a clear error naming the rule or node
  that ran away (a wrong rule making a cross product, a recursion that
  keeps growing). They need not be exact. Where a guard trips may depend
  on statement and literal order, and the reference says so plainly; the
  model and the findings never depend on order (the property tests check
  it).
* **Structural limits that protect Ruby itself**, such as the 256
  columns per declaration that keep `Data.define` from overflowing the
  stack (R59), and no Ruby recursion proportional to the input.
* **A stated non-goal** in the design and the README: Strata does not
  bound resources against adversarial programs or data; run untrusted
  input under operating-system limits. A later user who needs more
  raises it then.

Consequences for the code imported from part 3:

* Delete the charging subtleties that part 3's `Budget` grew across three
  review rounds: string hashing charges, index posting and construction
  charges, memo-key width charges, finding and constraint-combination
  memory charges. Keep a simple rows cap and step count.
* Part 3's three open High findings (the third review round, copied into
  the repository under `docs/reviews/`) were all about hostile programs:
  index row-ID lists, aggregate memo keys, eagerly compiled plan
  variants. Under this model they are not findings. Compiling plan
  variants lazily is still worth doing, for speed and simplicity.
* Edit LANGUAGE.md R46, R59 and R60 and the design's sections 7.4, 8 and
  12 (docs/design.md numbering) in place to this model, present tense. Delete or rewrite the spec
  cases that test the deleted charges; keep those for the structural
  limits and the runaway guards.

Part 3 also filed these (they belong in the repository's `TODO.md`):

* [Medium] plans are compiled again on every check, and a database does
  not keep its check result (design 6.2, 8): part 4's work.
* [Low] the evaluator works out what each node reads separately from the
  program's graph.
* [Low] parsing facts is slow: about 120 microseconds a fact, 1.5-2.3 s
  for 12,200 facts. This is the bottleneck for large tables (part 2's
  lexer and parser).
* [Low] `Limits` and `Model#rows` raise `ArgumentError` and `KeyError`,
  which belong under `Strata::Error`.

## 4. The repository

`/Users/stas/projects/strata`, a fresh start (no history carried over):
one import commit of parts 1-3 from lispm-unkernel commit 97da57e6, laid
out as a gem (`lib/`, `test/`, `LANGUAGE.md`, `docs/design.md`, a
gemspec, MIT `LICENSE`, `README.md`, `CLAUDE.md`, `TODO.md`, and this
handoff as `docs/handoff.md`). `CLAUDE.md` carries lispm's rules for
Ruby, design, tests, committing (a code-review subagent before each
commit; the external `aireview` review per work package) and documents.
Run the suite with `rake test` (or `make check`, whichever the
repository has); the Ruby floor is 3.2.

## 5. The work, in order

Each item is one agent of at most about 100 tool calls ending in one
reviewed commit (the owner's rule on delegation: narrow tasks, fresh
agents, briefs with file pointers and a stopping condition).

1. **Simplify to the threat model** (section 3): delete the charging
   subtleties, keep the runaway guards and the structural limits,
   compile plan variants lazily, and edit the reference, the design and
   the spec cases in place.
2. **Part 4, the Ruby interface** (design sections 5.1-5.8, 6.2, 8):
   `db.with`, `db.without`, `db.replace` returning new databases,
   refused no-op edits (R55), sharing unchanged work after an edit
   (design 6.2: one graph, recompute only what an edit reaches; relic's
   reuse of earlier results is a reference), a database keeping its
   check result, row access (`db[:relation]`, `fetch` by key, Enumerators
   of `Data`), queries by pattern and by query string (R58), `dump`
   (R61), programs and facts from Ruby values (5.7), and the
   `statements:` argument. The spec runner then runs the 33 cases part
   3 skipped. Property test from design section 9: edit equals rebuild,
   with its seeded failure.
3. **Fact parsing speed**: the lexer and parser on facts, measured
   before and after on a synthetic table of about 12,000 facts.
4. **Part 3 follow-ups**: the node-reads duplication; the error classes.
5. **Release readiness** when the owner wants it: README with worked
   examples, gemspec, a `strata` command (`tools/strata` in the design:
   check files, answer a query from the shell).

## 6. What lispm needs from Strata

lispm vendors Strata at a pinned commit, with digests, as it vendors
awklog (`vendor/awklog/README` and `tests/tools/test_awklog.rb` show the
pattern), once part 4 is done. Then lispm runs E1's remaining parts
itself: port `devices` and `layout` with their loaders and rules tests,
and measure against its profile-datalog.md section 10.

E1 wins (design section 10, decision 5) if:

* the ported loaders' models equal today's;
* lispm's generated headers stay byte-identical;
* each column is named once;
* no negative test case starts a process (each is an in-memory edit
  plus a one-element pattern over all findings);
* neither loads nor negative suites are slower than awklog's
  (devices 0.65 s and layout 0.66 s per load; devices' negative suite
  7 s wall, 58 s CPU).

So the interface lispm relies on is: build a program from `.dl` files
once per process; build a database from facts files; `check` and
`check!`; findings as `Data` with labels, bindings and rows; rows as
`Data` read by relation and key; `with`, `without` and `replace`; and
`Strata.dump` for the facts writer. Its tables are small (about 1,000
to 2,500 facts, 200-400 lines of rules, at most 7 columns per relation,
12 functions, 4 aggregates, no queries in files).

Things in lispm that wait on E1's outcome: its shared rules-test
harness and the adoption of awklog's `matches` and `distinct` (both
superseded if E1 wins), and the facts writer's fill rework
(`TODO.md`, Profile extractors).

## 7. Process notes from the work so far

* **Squash onto your own base, then rebase.** Twice an agent squashed
  with `git reset --soft` onto a branch that had moved, which silently
  reverted thousands of lines of other work; both times the agent
  caught it from `git diff --stat` against the target. Check that diff
  stat before every merge.
* Codex's reviews of part 3 kept finding resource-accounting gaps
  against hostile programs. That model is out of scope (section 3); say
  so in every review prompt, or the reviewer will keep raising it.
* The `aireview` tool takes `aireview -r BASE OUTPUT PROMPT-FILE`, run
  inside the checkout; the output path must not exist and the prompt
  must be a file. Its sandbox has Ruby 2.6, so it cannot run the suite;
  run it yourself and tell the reviewer the results.
* Shared scratch directories collide between parallel agents; give
  each agent its own scratch directory.

## 8. Note for the next agent

Paste this to start the next session in the Strata repository:

> You are continuing Strata, an in-process Ruby Datalog engine, in its own
> repository at `/Users/stas/projects/strata`. Read `CLAUDE.md` first and
> follow it; then read `docs/handoff.md` in full (it is the origin brief:
> what exists, the settled decisions, the threat model, the work order and
> what the first user, lispm-unkernel, needs), then `LANGUAGE.md` (the
> specification, which wins over the design) and `docs/design.md`.
>
> The threat model is decided: Strata does not defend against hostile
> programs or data. Keep runaway guards (a derived-rows cap and a step
> budget, as mistake detectors that name the rule that ran away) and the
> structural limits that protect Ruby itself; state the non-goal in the
> design and the README. Say so in every review prompt.
>
> Your first task is work item 1 of `docs/handoff.md` section 5: simplify
> the imported evaluator to that model. Delete the charging subtleties
> (string hashing, index postings and construction, memo-key widths,
> finding and combination memory), keep a simple rows cap and step count,
> compile plan variants lazily, and edit LANGUAGE.md R46, R59, R60, the
> design's sections 7.4, 8 and 12 (Risks; docs/design.md numbering), and the spec cases in place, present
> tense. Expect to delete more than you add. Done when the suite passes on
> Ruby 3.2 and the current Ruby, the reference and design describe the
> model, and `TODO.md` no longer lists the three hostile-program findings.
>
> Work in one narrow package at a time, each ending in one reviewed
> commit: a code-review subagent before committing (bugs, design, security
> within the stated model, readability with specific functions as
> evidence), then the external `aireview` review (`aireview -r BASE OUTPUT
> PROMPT-FILE` inside the checkout; Codex gpt-6.1-sol at xhigh). Fix every
> Critical and High finding, and every Medium or file it in `TODO.md`. Run
> targeted tests while developing and the full suite once before the
> commit. Commit locally on `main` and never push. Squash onto your own
> base commit, never `reset --soft` onto a branch that moved. End commit
> messages with the single trailer
> `Co-Authored-By: <your model name> <noreply@anthropic.com>`.
>
> After item 1, continue with section 5's list in order: part 4 (the Ruby
> interface: `with`, `without`, `replace`, sharing after an edit, rows,
> queries, `dump`), then fact-parsing speed, then the part 3 follow-ups.
> `~/relic` is the owner's own Datalog engine (C, BSD-2): borrow from it
> freely and cite the spec or file you took from. When part 4 is done,
> report to the owner: lispm-unkernel then vendors Strata and runs its
> experiment E1 (section 6).
