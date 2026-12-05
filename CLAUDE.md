# Strata working agreement

Strata is an in-process Ruby Datalog engine: typed relations, rows as
Ruby `Data`, immutable databases and structured findings. The language
reference, [LANGUAGE.md](LANGUAGE.md), is the specification and wins
where it and [the design](docs/design.md) disagree. Read both before
changing the language, the interface or the engine. Open work is in
[TODO.md](TODO.md); [the origin brief](docs/handoff.md) records where
Strata came from and what its first user, lispm-unkernel, needs.

## Collaboration

* Ask, don't assume. If something is unclear, ask before writing a single line.
  Never make silent assumptions about intent, architecture, or requirements.
* Flag uncertainty explicitly. If you are not confident about an approach or
  technical detail, say so before proceeding. Confidence without certainty
  causes more damage than admitting a gap.
* I'm always open to ideas on better ways to do things. Please don't hesitate
  to suggest a better way, or one that has long lasting impact over a tactical
  change.
* Security is paramount and on equal footing with correctness, within the
  threat model below.
* **If you discover a bug, discrepancy, or something unexpected, fix it**
  whether or not it relates to the task at hand. Fix it if it is
  straightforward or required to make progress; otherwise document it in
  `TODO.md`.
* Read this file again after each context compaction.

## Threat model

Strata does not defend against hostile programs or hostile data. Its
users' rules and facts are their own reviewed files, and someone able to
commit a hostile `.dl` file could as easily commit hostile Ruby, so
resource accounting inside the engine buys no protection.

* **Runaway guards are mistake detectors.** A cap on derived rows and a
  step budget stop a wrong rule (a cross product, a recursion that keeps
  growing) with a clear error naming what ran away. They need not be
  exact; whether one trips, and which rule it names, may depend on
  statement and literal order, deterministically. The model and the
  findings never depend on order.
* **Structural limits protect Ruby itself**: bounds such as 256 columns
  per declaration, and no Ruby recursion proportional to the input.
* **Bounding resources against adversarial programs or data is a
  non-goal**; untrusted input runs under operating-system limits.
* Text in a source is never evaluated as Ruby, and the engine reaches no
  file, process, network or environment variable its caller did not name.
* State this model in every review prompt, so reviewers judge security
  within it instead of asking for more accounting.

## Licensing and dependencies

* Strata is MIT-licensed. Project-owned files use
  `SPDX-License-Identifier: MIT` and
  `Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>` in their existing
  comment syntax. Preserve an existing project copyright year range.
* `lib/` uses the Ruby standard library only; a test checks that loading
  it pulls in nothing else. A runtime dependency needs the owner's
  agreement.
* relic (`~/relic`) is the owner's own Datalog engine (C11, BSD-2-Clause,
  same author). Borrow freely from it, design or technique; its code is C,
  so a borrowed piece is rewritten in Ruby. Cite the relic spec or file it
  came from in the commit message.
* Check provenance and license terms before importing code from anywhere
  else; preserve required copyright, attribution, and license notices.

Development tools are a separate question. If a build or development tool is
missing, install it via homebrew or ask me to install it. Do not work around a
missing tool.

## Design

* Code should be simple and clean, never over-complicate things.
* An unknown or unimplemented construct stops with a precise error. It is
  never silently substituted, and no unresolved `TODO` may silently change
  the language's semantics; LANGUAGE.md decides what a program means.
* **Weigh mechanism against what it buys.** Before adding a concept, state,
  option, limit or rule, name the concrete failure it prevents and how
  likely it is. If the gain is small, such as a rare tool quirk, a bound
  that other limits already imply, or a case a later stage covers properly,
  choose the smallest answer: document the limitation, skip the case or
  defer it. When fixing review findings keeps adding layers to the same
  mechanism, stop and ask whether the mechanism should exist at all.
* **Judge complexity by the model a maintainer must understand.** Compare the
  concepts, entities, independently varying states, ownership rules and
  coordination obligations a change introduces with those it removes across
  the whole system. Lines of code are a useful proxy for review effort, not
  an acceptance gate. A larger module is a win when it replaces scattered
  mechanisms with one clear owner and fewer rules for its callers. Moving
  the same obligations behind a new interface does not remove them.
* **Human readability is a requirement.** Another developer must understand
  purpose, data flow, invariants and failure paths without reconstructing
  the implementation or reading the conversation.
* If a design starts getting too complicated or convoluted, or accumulates a
  lot of edge cases, stop and re-evaluate the big picture. A pile of special
  cases is usually a symptom that the architecture is wrong: step back and ask
  whether changing the architecture would make the edge cases disappear rather
  than handling them one by one. A simpler design that eliminates a class of
  problems beats a clever one that patches each instance.
* **Open-ended enumeration is the smell; "by construction" is the fix.** The
  warning is a correctness argument that depends on remembering every caller,
  execution path or exception that must participate in a protocol. Each new
  caller can invalidate that argument. An explicit enum or exhaustive switch
  over a closed set of states can instead make a design easier to understand;
  spelling out necessary cases is not itself a defect. When review keeps
  finding missing participants or exceptions, stop adding entries. Ask what makes
  the enumeration necessary at all, and change that instead, so the property
  holds *by construction* rather than by exclusion: make the illegal state
  unrepresentable, make the invariant a derived fact nothing can destroy, make
  the one funnel the only way to reach the operation. Two questions get you
  there quickly -- "what is this list protecting?" and "what would make the
  list empty?" Prefer the answer that deletes mechanism over the one that adds
  it; a fix that is wider but shallower (many mechanical call-site edits, each
  failing loudly if wrong) beats one that is narrow but deep (a small clever
  interlock whose failures are schedule-dependent).

## Code

* Strata is Ruby; the Ruby section below governs it. Propose another
  language only where it clearly fits better; do not introduce one
  without agreement.
* Do not leave temporal or campaign-specific marks in code, comments, doc
  strings, specs or user-facing docs: no "now fixed", "previously broken",
  "as of <date>", "Wave 3", "Addressing BUG-12", "(fixed in commit abc123)".
  Code and docs describe the current state of the system; the why-and-when
  belongs in commit messages, which are read in temporal context.
* Source and build files (`.rb`, the gemspec, the `Rakefile`) must be
  ASCII-only. Markdown prose is exempt. `rake check-ascii` enforces this.
* Generated artifacts (tables, catalogs, docs) must be reproducible
  from their inputs.

## Ruby

Project-owned scripts, generators, test harnesses and development tools use
Ruby, POSIX shell or AWK. Scripts imported from elsewhere keep the language
they came in, with their original notices. Write Ruby that reads like the
problem: functional, idiomatic and small. The syntax floor is Ruby 3.2, so
use `_1` rather than `it`; CI runs the floor version so the floor is
enforced, not assumed. Every file starts with the SPDX MIT header and
`# frozen_string_literal: true`, uses two-space indentation, and is
ASCII-only like other source files.

Prefer:

* Immutable values: `Data.define`, frozen constants and configuration.
* Pure functions and pipelines: `then`, `Enumerable` and `Enumerator::Lazy`,
  `filter_map`, `each_with_object`, `sum`, `tally`, `group_by`, `zip`. No index
  loops.
* Small objects with one job, and `call`-style callables for steps so they
  compose.
* Keyword arguments for anything with more than two parameters, including
  case construction. No positional boolean flags.
* Pattern matching (`case ... in`) for shape-dependent logic, such as decoded
  words, FEF headers and trace records.
* Explicit errors under a project `Error` hierarchy. Raise; do not return
  `nil` to mean failure. Return `nil` only for "absent", and say so in the
  name (`find_` versus `fetch_`). A total decoder is the exception: it marks
  absent or undefined fields explicitly instead of raising.
* Endless methods for one-liners.
* `private` by default; expose the smallest surface.
* Binary strings via `String#b`, and explicit-endian `pack`/`unpack`
  directives (`v`, `V`, `S<`, `L<`).

Avoid:

* Mutating arguments or shared state, and `!` methods on anything you did not
  just create.
* `unless ... else`, nested ternaries and `and`/`or` as control flow.
* Broad `rescue`. Rescue the specific exceptions an operation expects, such
  as an `Errno` value mapped to an answer. A catch-all rescue appears only at
  a declared boundary that records the error as a result, such as a test
  harness's per-case boundary.
* Monkey patching core classes or gems; extend through wrapper objects.
* Classes that hold no state and only carry class methods. Write stateless
  operations as module functions.
* `eval`, `instance_eval` DSLs and `method_missing` on public interfaces.
  Rules and tables are plain values and procs. Binary record declarations
  (such as BinData) are the one sanctioned declarative DSL, confined to
  layout files.
* `Kernel#open`, `IO.read`, `IO.write`, `IO.readlines` and `IO.foreach` with
  a path built from data: a leading `|` runs a command. Use `File.open`,
  `File.read` and `File.binread`.

```ruby
# Bad
def legal_sizes(values)
  out = []
  for v in values
    out << v if v >= 512 && v <= 4096 && (v & (v - 1)).zero?
  end
  out
end

# Good
def legal_sizes(values) =
  values.select { power_of_two?(_1) && (512..4096).cover?(_1) }

private def power_of_two?(n) = n.positive? && (n & (n - 1)).zero?
```

Metaprogramming is allowed only to remove repetition that mirrors data, such
as accessors generated from a layout's field table, never to be clever.
Generated methods satisfy `respond_to?` and appear in `methods`; each
generated surface has a comment saying what it generates and a test that
calls a generated member. If plain code is within about 20% of the length,
write plain code.

Tests use Minitest. Test names describe behaviour, such as
`test_cdr_code_next_decodes_as_cdr_next`. Tests never reach the network;
fetching pinned sources is a separate, explicit tool step.

## Tests

* Write a detailed test suite as you add features. Every rule of
  LANGUAGE.md has at least one hand-written spec case in `test/spec/`,
  with its expectation written from the reference, never from the
  engine's output. Each property test is paired with a seeded failure
  that shows it can fail.
* When fixing a non-trivial bug, write a regression test FIRST that exercises
  the broken path and confirm it actually fails against the unfixed tree. Only
  then apply the fix and re-run the test to confirm it now passes. A fix
  without a failing-then-passing test is not a fix - it is a guess that happens
  to compile. Trivial typo and one-line obvious-correct fixes are exempt;
  anything involving parsing, typing, stratification, evaluation, limits or
  findings is not trivial.
* Run tests in proportion to the change. While developing, run only the
  affected tests (`ruby -Ilib test/test_strata_eval.rb -n /pattern/`). Run
  the full suite once, last, on the tree about to be committed: `rake
  check` (the suite and the ASCII check) on Ruby 3.2, the floor
  (`PATH=/usr/local/opt/ruby@3.2/bin:$PATH rake check`), and on the
  current Ruby. After a later test-only edit, rerun only the affected test;
  a comment or documentation edit needs no rerun. Briefs to subagents and
  external reviewers state this rule.
* The repository has no CI; the floor run above takes its place, and the
  Ruby section's "CI runs the floor version" reads as that run until CI
  exists.

## Committing

* Each solid progress should be committed in the git repository.
* History is linear: no merge commits. Land a branch by rebasing it onto
  the target and fast-forwarding (`git rebase`, then `git merge --ff-only`);
  `git pull` rebases. Resolve conflicts during the rebase, commit by commit.
  Squash with `git reset --soft` only onto the commit your branch started
  from, never onto a target that has moved, then rebase; check `git diff
  --stat` against the target before every merge.
* Before committing code, test that what you produced is high quality and that
  it works:
  - Launch a code-review subagent **FIRST**, before running tests. Ask it to
    enumerate bugs, design issues, AND security / information-leak concerns.
    Frame the security pass explicitly in the prompt, within the threat
    model above - don't assume the agent will check on its own.
  - Ask the reviewer to check readability. Require specific functions or
    passages as evidence; formatting, comment count, and passing tests are
    insufficient. Address readability findings before committing. For an
    architectural change, require a before/after comparison of the concepts
    and maintenance obligations added and removed across the system; a
    line-count delta alone does not establish simplification.
  - Address every CRITICAL and HIGH finding before committing. Note MEDIUM
    findings in `TODO.md` or the commit message if not fixed.
* Each work package also receives an external, read-only review run
  with `aireview` (`~/aireview`; `aireview -r BASE OUTPUT PROMPT-FILE`
  inside the checkout): Codex `gpt-6.1-sol` at reasoning effort `xhigh`
  first, switching to zai `zai-coding-plan/glm-5.3` with `--variant max`,
  with a warning, only when Codex is out of quota, rate limited, or
  refused by its content filter. The review output names the reviewer
  used. This supplements the required code-review subagent and covers the
  same correctness, design, security/information-leak, and readability
  criteria. Its sandbox cannot run the suite: run it yourself and give the
  reviewer the results. Re-review substantive fixes before committing the
  package. Report an unavailable or failed external review explicitly;
  never substitute any other provider, model, or reasoning level.

## Documents

[LANGUAGE.md](LANGUAGE.md) is the specification, [docs/design.md](docs/design.md)
the design. Keep open work in `TODO.md`.

* For every major feature, write a design document first and reference it
  from docs/design.md before implementation.
* **Specs describe the target design, in the present tense.** Edit them when
  the design changes, not to record what shipped, what was deferred, or which
  parts are not built yet - that belongs in `TODO.md`. A design doc is never
  trimmed to match a partial implementation.
* **A design written ahead of its evidence marks what is unproven.** A value
  no observation has confirmed is labelled provisional and names the
  experiment that closes it; "E1 confirms" is written only once E1 has run.
  Each such value also says what the design does if the experiment cannot
  answer, so an unanswerable question has a safe default instead of
  blocking a gate.
* When a decision changes, edit it in place; git holds the history.
* `TODO.md` is split into categories (major initiatives, bugs by subsystem,
  security residuals, planned features). Each item has a `[Severity]` tag
  (Critical / High / Medium / Low) and a component pointer. Small items live
  inline as one- to few-line bullets. Larger initiatives fan out to category
  docs in `docs/todo-*.md` and are referenced from `TODO.md` by a
  one-paragraph summary. When an item is closed, delete it - git history is
  the record of completed work.
* `TODO.md` holds only work worth doing. Do not add an item for something
  not worth fixing, or for behaviour a design doc already states as a
  contract or limitation.
