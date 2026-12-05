Reviewer output of the third aireview round on part 3 (lispm-unkernel commit 97da57e6), kept verbatim as the record of why the threat model was decided (docs/handoff.md section 3).

```text
Reviewer: codex gpt-6.1-sol xhigh

The three fixes are correctly applied, but three **High** findings remain:

1. **High — Index row-ID lists bypass both budgets.** In [store.rb:107](/Users/stas/projects/lispm-unkernel/.claude/worktrees/agent-a5173779811c0a62c/tools/lib/strata/store.rb:107), only a new key costs a cell; every matching row appends another uncharged ID. Hashing integer keys adds zero steps. With 100,000 rows sharing 16 constant columns, 10,000 negations over distinct column subsets can retain roughly **8 GB of IDs** while counting only about **110,000 cells and 10,000 steps**. Account for posting storage and index construction work.

2. **High — Aggregate memo keys still cost one cell regardless of width.** [plan.rb:432](/Users/stas/projects/lispm-unkernel/.claude/worktrees/agent-a5173779811c0a62c/tools/lib/strata/plan.rb:432) retains the entire shared-values array for one cell, leaving the aggregate equivalent of the constraint-width defect. A valid rule with two scans of a 1,000-row relation and 16 singleton, 256-column atoms can memoize one million 4,098-value keys while deriving one output row. That represents approximately **33 GB of array entries**, at about **one million cells and 35 million steps**. Charge memo keys by width before retaining them.

3. **High — Empty recursive nodes can exhaust memory during plan construction.** [evaluator.rb:127](/Users/stas/projects/lispm-unkernel/.claude/worktrees/agent-a5173779811c0a62c/tools/lib/strata/evaluator.rb:127) eagerly compiles every variant before testing `due?`. Each compilation duplicates binding maps at [plan.rb:229](/Users/stas/projects/lispm-unkernel/.claude/worktrees/agent-a5173779811c0a62c/tools/lib/strata/plan.rb:229), and the scan closures retain those maps through their `bound` argument. A legal 256-atom recursive rule, pairing atoms with 256 variables each, can retain approximately **one billion binding-map entries**, even with an empty relation and zero cells or steps charged. Compile variants when needed and eliminate retained binding snapshots.

No semantic regression was identified in the three edits themselves. Validation was static: the available system Ruby is 2.6, and the sandbox blocks the installed Ruby 4.0.7, so the Strata suite could not run. No files were changed.

END OF REVIEW
```
