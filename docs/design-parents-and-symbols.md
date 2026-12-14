# References, known values, wider symbols and wider statements

This document designs five additions to Strata that a second user's
tables need: a declared parent for a relation, a static check of
constants against the values a program itself states, symbols with
upper-case letters, two functions that turn text into a symbol, and
rows added to any relation. It extends [the design](design.md);
[LANGUAGE.md](../LANGUAGE.md) holds the rules and wins where the two
disagree. Rule numbers R62 and R63 are new; every other number is a
rule of the reference that changes.

The second user's tables are many relations and many derived rows.
Its generator nests each child relation's rows under a parent row
and reads that nesting from the declarations, and its negative tests
each add a few rows to one checked database and expect one constraint
to fire.

## 1. The additions and the idea behind each

Each addition is stated as one idea the language already half holds,
completed, and not as a feature beside it.

| Idea | Completes | Rules |
|---|---|---|
| A *reference*: k columns that name a row of another relation by its first k columns | the domain column, which is the case k = 1 | R63, R13, R15, R17, R20, R44, R52 |
| A constant must be a possible value of its column | typing, which already checks a constant's base type | R30, R62 |
| A symbol is a colon and letters, digits and underscores | R7, which tied a symbol's spelling to a relation's | R7, R56 |
| Text and symbols convert both ways | `string`, which converts one way | R37, R38, R39 |
| A database adds statements to its program and never takes one away: a facts source or an edit states a row of any relation, and no edit removes a row a rules source states | the statement (R22), which a facts source or an edit makes as a rules source does | R23, R55, R57 |

Left out, each for want of a need that pays for it:

* **Totality over a product of domains** (`some per (a, b)` over every
  combination of two domains' values). No table uses it, a constraint
  with a negated atom says it, and it is the one form whose cost is a
  product.
* **Several parents for one relation.** No table uses it; one parent
  keeps the nesting a forest a consumer walks without choices. (A parent
  clause may name any of the relation's columns, and several constraints
  may carry one label: docs/design-labels-blocks-and-text.md.)
* **A tabular fact form and prose on a constraint.** Each is a separate
  decision with no table depending on it.

A string-joining aggregate and edits read from facts text are designed
in [design-join-and-named-edits.md](design-join-and-named-edits.md).

## 2. References

### 2.1 One concept for domains and parents

A *reference* of a relation is a list of its columns and a *target*
relation: the columns' values, taken together, must be the first
columns' values of some row of the target. A relation has two sources
of references:

* each column typed by a domain (R13) is a reference of that one column
  to the domain;
* a parent clause is a reference of k of the relation's columns to its
  parent's first k (docs/design-labels-blocks-and-text.md section 5).

```
relation field(record: symbol, column: symbol).
relation field_type(record: record, column: symbol, enum: enum)
    one per (record, column), in field(record, column).
```

`field_type` has three references: `record` to `record`, `enum` to
`enum`, and `(record, column)` to `field`. Everything below is
said once, of references: what a broken one reports, what a key may
range over, and what depends on what.

A target is matched by position: its first k columns. That is R13's
existing rule for a domain (its first column) and R21's for a block
(the head's first column), widened; the columns of the referring
relation are always named.

### 2.2 R63: parent clauses

**R63. Parent clauses.** A clause `in r(c1, ..., ck)`, k >= 1, makes
`r` the relation's *parent*: a reference (R13) of c1 to ck, in the
clause's order, to `r`'s first k columns (the mapping of
docs/design-labels-blocks-and-text.md section 5.3).
Building the program raises `ProgramError` when: a declaration has two
parent clauses; `r` is not a declared relation; some ci is not a
column of the declaration; the clause names a column twice; k exceeds the number
of columns of `r`; the base type of some ci is not the base type of the
i-th column of `r`; the first k columns of `r` are no declared key of
`r`; or the parents lead back round to a relation already passed, a
relation that is its own parent included.

`in` is an ordinary name outside a clause (R4). A one-column parent may
stand beside a domain type on the same column: the type gives the
column's base type and the values the domain allows, the parent the
values the relation nests under and its place in the nesting. R63
compares base types only, so neither set need lie in the other; a row's
value must be in both (R20), and a key over the column ranges over the
values both hold (section 2.4).

**The matched columns are a key of the parent.** The first k columns of
`r` are a declared key of `r` when `r` has exactly k columns, or
declares a `lone` or `one` clause whose key is exactly its first k
columns, in any order: the equality of keys R15 already uses for two
clauses of one declaration. Anything else is refused, a `lone` or
`one` over fewer of the first k columns (`lone per record` under `in
r(record, column)`) and a `lone` without `per` included. Those make the
first k columns unique too, but a relation nested under two columns
whose first alone is unique is more likely a mistaken parent clause
than a design, and the exact form is the property the second user's
loader checks; such a parent states `lone per (record, column)` as
well.

The reason is what a parent is for. A consumer nests each child row
under the parent row its values in c1 to ck, in the clause's order,
name (docs/design-labels-blocks-and-text.md section 5.3). A reference alone says
that such a row exists (R20); if two rows of `r` begin with the same k
values, the child row nests under both, or under whichever the consumer
finds first. With the key, a child row of a model has exactly one
parent row: at least one because a model has no `Dangling`, at most one
because it has no `Duplicate` (R16). A relation is a set of rows, so a
parent of exactly k columns holds each combination once with no clause,
and R15 refuses a `lone` key naming every column, which is why that
case is allowed without one.

The key is declared, not proven: the program is refused for a missing
clause, and data that breaks the clause is a `Duplicate` finding of the
parent like any other. The rule concerns parents only. A domain column
needs no key in its domain, whose values are the set of its first
values however many rows hold each.

The error is a `ProgramError` located at the declaration that holds the
parent clause, as R63's other errors are, although the clause to add
belongs in the parent's declaration. The message begins with the
reason, before any name, then gives the clause to declare, the
parent's name and the offending parent clause, so that a wide key or a
long parent name cut by the message limit never loses the reason:

```
(text):3:1: a parent needs a lone or one clause over its first 2 columns, so that a row nests under one of its rows: lone per (record, column): parent field: in field(record, column)
```

The clause to declare is `lone per` the parent's first k columns, or,
when the parent already has a `some` clause over exactly those columns,
which a `lone` beside it would repeat (R15), `one per` them in place of
it: `one per (record, column) in place of some per (record, column)`.
The columns in the message are the parent's own first k column names,
which may differ from the child's.

**Risk to existing declarations: provisional.** A program whose parent
has more than k columns and no such clause is refused until the clause
is added in the parent's declaration, as the message advises: `one per
...` in place of an existing `some per ...` over those columns, else
`lone per ...`. The second
user reports that its loader already checks that every parent's matched
columns are unique, so its tables hold the property and need only the
clause where it is not yet written. Experiment E3: build the second
user's programs with the rule in place; each refusal is closed by
adding the clause, and a `Duplicate` that then appears is a nesting the
loader's own check should have refused. If E3 cannot run, the rule
lands as designed and the second user adds the clauses when it next
updates. The first user's tables are not known to declare a parent
(**provisional**: not inspected); if they do, the same holds for them.

Parent cycles are refused although they could be evaluated (their
relations would form one node, as mutually typed relations do): a
consumer walking the nesting needs a forest, and with one parent per
relation the check is a walk up one chain, as R13's walk through first
columns is.

### 2.3 R20: a broken reference is `Dangling`

R20 keeps its first half (`Misfit`) and states the second of
references: a row whose values in a reference's columns are not, in
order, the first values of some row of the target, stated or derived,
gives a `Dangling` finding with `row`, `columns` (the reference's
columns, in order) and `target` (the target's name). A reference with a
`Misfit` in one of its columns gives no `Dangling`. Each reference
reports on its own, so a row may dangle from its column's domain and
from its parent at once. A parent that is the domain of its one column
is the same reference as that column's, columns and target alike, and
the relation's list holds it once, so a row missing from it gives one
`Dangling`, not two equal ones.

`Dangling#columns` and `#target` replace `Dangling#column`. One finding
kind serves both sources of references, the seven kinds stay seven, and
a domain column's finding now also says which relation the value was
missing from. This changes a field the first user may read
(**provisional**: its harness has not been inspected). If it does read
`column`, it changes that one reading when it next updates Strata; no
alias is kept, since two names for one field would be the duplication
this section removes.

### 2.4 R15, R17, R18: a key ranges over what its references admit

R15 allows `some` and `one` with a key when the key's columns are
exactly the columns of at least one of the relation's references, in
any order. The key *ranges over* the combinations of values of its
columns that the references admit in the key's columns, each by its
leading columns within the key:

* **The combinations** are the first values of the rows of one target:
  that of the first reference in the relation's list (domain columns in
  column order, then the parent; section 2.5) whose columns are exactly
  the key's.
* **Every other reference** filters them by its *prefix*, the longest
  run of its leading columns that lies among the key's: a combination
  stays when its values in those columns, in that reference's order,
  are the first values of some row of that reference's target. A
  domain's prefix is its one column when the key holds it; a parent's
  is the first j columns its clause names when those are key columns, all of them when
  the key holds every one. The `firsts` set of the target's first j
  values answers the probe. That cache is keyed by target and width,
  so it is shared with the `Dangling` check when j is the reference's
  width; a parent filtering by a proper prefix costs one more pass over
  the parent's rows for that width.

R17 requires, for each combination in that range, at least one row
holding it in the key's columns; each combination without one gives a
`Missing` whose `key` maps the key's columns, in the clause's order, to
the combination. For a key no other reference filters, the range is
that target's first values. A reference whose first column is not in
the key plays no part: filtering by a later column alone would need a
projection of its target onto that column, which nothing builds.

Which reference gives the combinations decides only where the work
starts, not the range: that reference admits exactly its own target's
combinations, so the range is the set every reference admits by its
prefix, whichever of two references with exactly the key's columns
comes first. The rule prefers no target.

The range is what the references admit in the key's columns. A row
must match every reference, or it is `Dangling` from the one it misses
(R20); a row matching a reference holds, in its prefix, the first
values of some row of the target. So a combination whose values in a
reference's prefix begin no row of its target can be held only by a
dangling row, and requiring a row for it would be a `Missing` that no
clean database can remove. The range does not promise the converse: a
combination in it may be completable only by a row that dangles on a
column outside the key. With `c(a: da, b: db) in p(a, b), some per a`,
`da` holding `x`, `db` holding `ok` and `p` holding only `(x, bad)`,
the key ranges over `x` and reports it `Missing`, yet any row with
`a = x` dangles from `p` or from `db`. Ruling that out would need the
whole row's references joined, which a key over some of the columns
does not ask for; the `Missing` there is correct, and the `Dangling` of
any row that tries names the column at fault. The reference with
exactly the key's columns is required so that no key ranges over a
product of domains (section 1).

```
relation d(n: symbol).
relation p(a: symbol, b: symbol).
relation c(a: d, b: symbol) in p(a, b), some per a.
```

Here `d` gives the values of `some per a` and the parent filters them
by its prefix `(a)`: a value of `d` that begins no row of `p` needs no
row, since a row holding it dangles from `p`.

A key has more than one reference on its columns or a subset of them in
two cases. In the first, a one-column parent stands on a column typed
by another domain; both references have the key's one column, the
domain's gives the values and the parent's filters them, and the range
is the values both targets hold:

* **A parent narrower than the domain.** The key ranges over the
  parent's values. A domain value the parent lacks needs no row.
* **A domain narrower than the parent.** The key ranges over the
  domain's values. A second user's declaration is this case:

  ```
  relation label(kind: shade, text: string)
      one per kind, in color(kind).
  ```

  `shade` holds some of the values of `color`. Ranging over
  the parent alone, the clause reports a `Missing` finding for
  each value of `color` that is no `shade`, and no row can
  answer any of them, since a row holding such a value dangles from
  `shade`. Ranging over what both admit, the clause requires a
  row for each `shade` and the relation still nests under
  `color`.
* **Neither inside the other.** The key ranges over the values common
  to both; a value only one target holds needs no row and admits none.

In the second, a key of several columns is the columns of a parent,
and some of them are typed by domains. Only the parent has exactly the
key's columns, so it gives the combinations, and each such domain
filters them by its one column:

```
relation wide_column(record: symbol, column: symbol).
relation cell(record: narrow, column: symbol, width: integer)
    one per (record, column), in wide_column(record, column).
```

With `wide_column` naming records that `narrow` does not hold, the key
ranges over the combinations of `wide_column` whose record `narrow`
holds. A combination whose record is no `narrow` needs no row: a row
holding it dangles from `narrow`, so ranging over the parent alone
would give a `Missing` for it that no row can answer, the one-column
case above with two columns.

Every reference stays in the relation's list, and each still reports
its own `Dangling` (section 2.3). The range decides only what `some`
requires; what a row may hold is R20's rule, unchanged.

The parent and the domain keep the roles section 2.2 gives them: the
parent says where the relation nests, the domain which values its
column allows. Neither role is "the values a key must cover"; that set
is derived from both.

R18 is unchanged: `one` is `lone` and `some` over the same key. R15's
refusal of a `lone` or `one` key naming every column stands, so a
relation whose columns are all parent columns says `some`.

### 2.5 Dependencies and order

* **R44.** A relation depends on the target of each of its references.
  For domains this is the existing rule. So a target's node is
  complete, or is the relation's own node, before the references are
  checked, and a relation whose parent is unclean in an earlier node is
  skipped (R50) like the reader of any unclean relation; its own node
  is not skipped for itself.
* **R51.** Unchanged: a `Dangling` is located at the row's first
  statement, or at the head of the first rule that derives it.
* **R52.** `Dangling` findings of one location order by row (R11), then
  by the position of the reference's first column, then by its number of
  columns, then a column's domain before a one-column parent on that
  column, the one tie the other keys leave within a relation. Rows of
  one edit in different relations share a location; their findings
  order first by relation name, for `Misfit` as for `Dangling`, so rows
  of different relations are never compared.
* **R21.** A block under a head of the inner relation's parent fills
  the columns the parent clause names from the head's first k values,
  by the mapping of docs/design-labels-blocks-and-text.md section 5.3;
  that design's section 6 gives the rule.

### 2.6 The interface

`Program#relations` is the declared schema: a frozen Hash from each
relation's name to its `Relation`, in declaration order. These members
join the public interface (design.md section 5):

| Member | Is |
|---|---|
| `Relation#name`, `#columns`, `#clauses`, `#parent` | the declaration; `parent` is `nil` when the relation has none |
| `Column#name`, `#type`, `#base` | the type as written and the base type it leads to |
| `Clause#word`, `#key` | `:lone`, `:some` or `:one`, and the key columns, `[]` without `per` |
| `Parent#relation`, `#columns` | the parent's name and the columns c1 to ck |

The parent is a member of its own and not an entry of `clauses`: a
clause is a word and a key, a parent a relation and columns, and a
consumer asking what a relation is nested under should not search a
list. `Program#constraints` gives each constraint's `label`.

### 2.7 Implementation

* `lib/strata/parser.rb`, `lib/strata/syntax.rb`: the clause grammar
  accepts `in name(columns)`; `Syntax.print` writes it.
* `lib/strata/declarations.rb`: `Parent`, the checks of R63, and each
  relation's list of references, built once from its domain columns and
  its parent. The key rule of R15 and the dependency edges of
  `lib/strata/program.rb` read that list, not the columns' types.
  `Relation#key_range` gives, for a key, the reference that gives its
  combinations, the first entry of the list with exactly the key's
  columns, and the filters, every other entry with a non-empty prefix
  among the key's columns, cut to that prefix; no entry is preferred
  for its source. A filter has one column, a domain's, unless it is a
  wider parent's prefix within the key. The clause check of R15 needs at least one reference over a
  `some` or `one` key.
* `lib/strata/declarations.rb`: the key of a parent's matched columns
  is checked once every declaration is resolved, beside the forest
  check (`forest`), because it reads the parent's resolved clauses,
  which `parent`, run as each declaration resolves, does not have. For
  each relation with a parent of more than k columns it asks whether a
  `lone` or `one` clause of the parent has the parent's first k column
  names as its key, compared as sorted lists, as `distinct_keys`
  compares keys.
* `lib/strata/evaluator.rb`, `lib/strata/findings.rb`: where a node's
  relations are checked against their declarations, one pass over the
  relation's rows probes, for each reference, a set of the target's
  first-k projections, and each `some` key is one pass over the first
  values of the target of the reference that gives its combinations,
  keeping each combination whose values in each filtering reference's
  columns that reference's set holds and that no row of the relation
  holds (`missing` and `uncovered` in `lib/strata/evaluator.rb`,
  which take the key's range: the giving reference and its filters).
  The positions of each filter's columns within the giving
  reference's are found once for each key, by column name, so a
  combination is projected onto a filter by position; a filter with the
  same one column as the giving reference projects to the combination
  itself. Each filter costs one set probe per combination. Both passes
  are linear in the rows and, like the `lone` checks, count no step
  (R60). The findings of one row share its row value and sort key.

The check probes each row once for each reference; it is not compiled
to a constraint plan, which would add step counting to something that
cannot run away.

## 3. A constant must be a possible value of its column

A constant in a rule that can never equal a value of the column it
stands for matches nothing, silently: a rule derives nothing, a
constraint never fires. Typing (R30) already refuses the constant of the
wrong base type. Two more cases are knowable when the program is built:
a constant outside its column's interval, and a constant that is no
value of a domain whose values the program itself states.

### 3.1 The constants concerned

In a rule, a constraint or a query, a constant *stands for* a column
when

* it is the term of that column in a positive or negated atom, inside
  aggregate braces or outside, or its expression in a head; or
* it is compared by `=` or `!=`, on either side, with a variable that
  fills that column in a positive atom of the same body, inside
  aggregate braces or outside (R42 says when a variable inside braces
  is the one outside). An assignment by `=` is such a comparison: in
  `h(n:) if w = 99, n = count { r(w:) }.` the `99` stands for `r`'s
  column `w`, which the shared `w` fills inside the braces. A variable
  written in parentheses, `(w) != 99`, counts as the variable.

A constant is an integer literal under any number of parentheses and
`-` signs, or a symbol or string literal under any number of
parentheses: R6 makes `-1` a constant in an atom, and in an expression
`x != -1`, `x != (-1)`, `x != -(1)` and `x != -(-9)` count as one too,
so every spelling of a value is checked alike. These are the
expressions the printer's `Syntax.bare` reduces to a single constant;
any other expression stands for no column.

Comparisons by `<`, `<=`, `>` and `>=` order values and may name a
bound that is no value; they are not concerned. The places concerned
are those where a constant meets a column directly: its own atom
argument or head expression, or one `=` or `!=` away from a variable
the column binds.

The check concerns where a constant is written, not where values flow.
A constant that reaches a column only through a variable `=` binds,
the variable filling no column of a positive atom of the body, is not
checked: in `h(k:) if k = :zz, not r(k:).` the constant stands for no
column of `r`, since `k` fills none in a positive atom, and `h`'s
column takes `k`, not the constant. Following the variable into the
columns it reaches would be dataflow analysis, a larger mechanism for a
rarer mistake; where such a value lands in a head column, R20 still
reports it as a finding.

### 3.2 R30: intervals

Under R30, a constant that stands for a column and lies outside the
interval the column's type leads to (R13, through domains) raises
`ProgramError`. This holds in rules, constraints and queries alike,
since no database of any program holds such a value in a clean row. A
fact's constant outside its interval stays a `Misfit` finding (R20): a
fact is data, and data is reported, not refused.

### 3.3 R62: known values

A domain is *closed* when at least one rules source states a row of it
and no rule derives it. Its *known values* are the first-column values
of the rows the rules sources state. A domain that only facts sources
state, and a derived one, are open.

**R62. Constants of a closed domain.** In a rule or a constraint, a
constant that stands for a column typed by a closed domain and is not
one of the domain's known values raises `ProgramError` when the program
is built, located at the statement, its message naming the constant and
the domain.

The domain is the column's own type. A column typed by an open domain
whose first column is typed by a closed one is not checked: the open
domain's values are whatever its rows hold, and a row outside the closed
domain is that row's `Dangling`, not the rule's mistake.

The reason differs from R30's. A database may add values to a closed
domain (section 6), so such a constant could match in some database.
R62 says something about the program alone: its rules name only values
its own sources state. A closed domain is a vocabulary the program
defines, and a rule using a word outside it is misspelt whatever a
database later adds. For that reason a query is exempt: it belongs to a
database, not to the program, and may name a value that database
added.

Because a database only adds statements (section 6), R62 is checked
once, when the program is built, and holds of every database of the
program with nothing checked again.

R62 is the first `ProgramError` that depends on the values of stated
rows, and moving a domain's facts from a rules source to a facts source
turns it off for that domain. Both follow from the role a rules source
already has in design.md section 4: it is where a program states its
closed vocabularies.

### 3.4 Risk to existing tables: provisional

Sections 3.2 and 3.3 turn constants that today match nothing into
errors. Such a constant is a mistake, but the first user's tables have
never been checked for one, and R30 said in so many words that an
out-of-interval constant was legal. Experiment E2: build the first
user's programs with both checks in place. Each refusal is either a
real mistake, fixed in the tables, or a deliberate use, in which case
the check that refused it is narrowed before it lands. If E2 cannot
run, both land as designed and the first user fixes or reports what
they refuse when it next updates.

A second user has built all its own tables with both checks in place:
its specs, samples, data facts and extensions. Neither check refused
a constant, and R62 refused a misspelling injected into a rule to see
it fire. That shows the checks accept a large, correct body of tables
and catch the mistake they are for. It is not E2: E2 is defined over
the first user's tables, which no build with either check has read,
and it remains open with the default above.

### 3.5 Implementation

`lib/strata/program.rb` computes the known values of every closed
domain (a relation that types some column, that its rules sources state
and that no rule derives) from the declarations, facts and rule heads it
already holds, and hands them to the checker for each rule and
constraint; a query is checked with none. `lib/strata/checker.rb`, which
types bodies and heads (R30), checks constants in one pass after every
base type agrees: it walks the body's literals with their scopes, the
same walk that finds the atoms to type and the comparisons to check,
collects the columns each variable fills in positive atoms, and sends
each constant and the column it stands for through one check, against
the interval of `Column#root` and, for a column whose type is a domain
with known values, against those values.

## 4. Symbols

**R7.** A symbol literal is a colon immediately followed by an ASCII
letter and then any number of ASCII letters, digits and underscores
(`:[A-Za-z][A-Za-z0-9_]*`). **R56** accepts a Ruby `Symbol` whose name
is such a spelling. Symbols differing in case are different values,
ordered by code point (R11): `:Has` before `:hasOwnProperty` before
`:has_own_property` before `:hasownproperty`.

Names (R4) are unchanged: relations, columns, variables and labels stay
`[a-z][a-z0-9_]*`, and an upper-case letter still starts no token. In a
symbol the colon starts the token, so no rule about names is touched.
Every name is still a symbol's spelling, which `Report#skipped` and the
schema interface rely on; not every symbol's spelling is a name, and
nothing needs it to be.

A leading capital is allowed although the second user asked only for
capitals after a lower-case letter. "A letter, then letters, digits and
underscores" is one rule; "a lower-case letter, then either case" is a
rule and an exception with no reason behind the exception, and the
names that prompt this (member names of another language, Unicode
property names) have leading capitals as often as not.

Implementation: one pattern, `Lexer::SYMBOL_NAME`, from which
`Lexer::SYMBOL` (and so `lib/strata/fact_reader.rb`) and
`lib/strata/value.rb` take the symbol spelling instead of from `NAME`.
Printing (R61) writes a name as it is. R5's `a::b` still reads as a column token and a symbol.

## 5. `symbol` and `is_symbol`

Added to R37 and the catalogue of R38:

| Function | Arguments | Result | Can fail |
|---|---|---|---|
| `symbol` | string | symbol | yes |
| `is_symbol` | string | integer | no |

* `symbol(s)` is the symbol whose name is s, the inverse of `string` on
  symbols: `symbol(string(x))` is x for every symbol x whose name is at
  most 65,536 bytes, the longest text `string` gives. It fails (R39)
  when s is not the spelling of a symbol (R7); the `Failure` names the
  operation `:symbol` and the operand s.
* `is_symbol(s)` is `1` when `symbol(s)` would succeed and `0`
  otherwise. Strata has no boolean type, so a test is an integer
  compared in a literal, as `index(s, t) = 0` is: `is_symbol(w) = 1`
  guards a `symbol(w)` in the same body wherever the two stand, by R40's
  "false beats failed".

`symbol` takes a string only. `string` takes every base type because
every value has a text; no integer spells a symbol, so a wider `symbol`
would only add a way to fail.

Implementation: two entries in the function table of
`lib/strata/plan.rb` and their types in `lib/strata/checker.rb`, sharing
the spelling pattern of section 4.

## 6. A database adds statements and removes none of its program's

### 6.1 The rules

Confining a facts source and an edit to relations the rules neither
state nor derive would refuse the second user's negative tests, which
add rows to relations the rules state and derive. Letting `with` do so
while a facts source may not would split one rule into two; instead one
rule covers both:

**R23.** A facts source may state rows of any relation.

**R57.** `with` takes rows of any relation. `without` and `replace`
remove only a row that no rules source states; removing one a rules
source states raises `RowError`.

**R55** is unchanged and already says what an added row means: the
check equals that of a database stating the same rows from the start,
apart from the edited rows' locations. R22's order (rules sources,
facts sources, edits) already covers a row stated in several places,
and a row a rule derives may be stated, as a rules source could always
do.

So the files and the Ruby interface obey one rule, as design.md
section 5.6 requires: anything may be added; what the program states
stays.

### 6.2 What the program's statements guarantee

A database's statements are its program's plus its own. Three things
follow by construction, with no check to maintain them:

* A rules source's facts hold in every database of its program, so
  "the rules sources say so" is true of every model.
* R62 holds of every database (section 3.3).
* An edit undoes exactly what facts sources and edits did: a row added
  by `with` can be removed by `without`, whatever its relation.

R23 does not guard against a facts file restating or extending a
vocabulary by mistake. A restated row is a `Restated` finding (R22),
and an added domain value that nothing expects shows in whatever is
total over the domain (`Missing`, R17). A role is what a source may
hold (R2): only a rules source declares, derives and
forbids.

### 6.3 Evaluation

Nothing new. A check after an edit already reuses every node that
neither holds nor reads a changed relation and evaluates the rest
(design.md section 6.2), and that rule does not ask which source states
the changed relation: the edited relation's node is evaluated again
with the added rows among its stated rows, its readers after it,
through negation and aggregates alike because reuse is by whole node.
There is no bookkeeping per row and none is added; the second user's
measurement of edits was made with node reuse alone.

Implementation: `Database.build` (`lib/strata/database.rb`) refuses no
relation, and `Database#edit` refuses only the removal of a row the
program's facts state. The evaluator takes stated rows for a relation
that also has rules as it takes a rules source's.

## 7. Tests

Each rule gets hand-written spec cases in `test/spec/`, expectations
written from the reference:

* **References (R63, R20, R15, R17):** a dangling parent reference
  stated and derived; a misfit in a parent column giving no `Dangling`;
  a row dangling from its domain and its parent at once, in R52's
  order; `some` and `one` over a one-column and a two-column parent,
  with a missing key, a duplicate key, and neither; a three-level
  chain; a parent in the relation's own node; a relation skipped under
  an unclean parent; each `ProgramError` of R63 and of the key rule;
  the interface members of section 2.6.
* **A key over several references (R15, R17):** `one per c` with a
  one-column parent narrower than the column's domain, where a domain
  value outside the parent needs no row and a parent value without a
  row is `Missing`; the same with the domain narrower than the parent,
  where a parent value outside the domain needs no row (the case that
  gives `Missing` findings when the key ranges over the parent alone)
  and a domain value without a row is `Missing`; neither inside the
  other, where only a common value without a row is `Missing`; in each
  direction a row holding a value outside the range, `Dangling` from
  the target that lacks it and answering no `Missing`. Each expectation
  differs from the one a key ranging over one fixed target gives, the
  parent in one direction and the domain in the other, so a rule
  preferring either fails a case.
* **A key of two columns over a parent and a domain (R15, R17):** the
  `cell` declaration of section 2.4, with `wide_column` holding
  combinations for a record `narrow` lacks and for two records it
  holds, one of them with no `cell` row: a combination whose record
  `narrow` lacks needs no row, the held record's combination without a
  row is `Missing`, and a row holding a combination outside the range
  is `Dangling` from `narrow` and answers no `Missing`. The same with
  the key written `per (column, record)`, the `Missing` key in that
  order. A rule that filters only by references with exactly the key's
  columns gives a `Missing` for the record `narrow` lacks and fails the
  case.
* **A key filtered by a prefix (R15, R17):** the `some per a` example
  of section 2.4 with `d` holding a value that begins no row of `p`,
  which needs no row, with a child row and without one; a parent that
  does not filter a key over its second column alone; and a key over a
  two-column parent whose columns
  are typed by two domains, each holding one value, where only the
  parent's combination both domains admit is `Missing`.
* **A parent's key (R63):** a parent of exactly k columns with no
  clause, accepted; a wider parent with `lone per` its first k columns,
  with `one per` them, and with the key's columns written in another
  order, each accepted; a wider parent with no clause, with a `some`
  clause over those columns, with `lone per` only the first of two
  matched columns, with a `lone` without `per`, and with `lone per` the
  matched columns and one more, each a `ProgramError` at the child's declaration whose message
  begins with the reason and names the parent and its columns; a
  domain column whose domain has several rows per first value,
  accepted; a parent with the clause and two rows sharing their first k
  values, a `Duplicate` of the parent and the child's node skipped.
* **R30, R62:** a constant outside an interval, and one outside a
  closed domain, in a positive atom, a negated atom, inside aggregate
  braces, in a head, and on each side of `=` and `!=`; a parenthesised
  variable, an integer under two minus signs, and an assignment to a
  variable filling a column inside braces; a correct constant; a closed
  domain of integers; a domain stated by a facts
  source and a derived one, both accepted; a `<` against a non-value
  accepted; a query refused by R30 and left alone by R62; a fact outside
  its interval still a `Misfit`.
* **R7, R56:** the literal, the order of four spellings differing in
  case, a mixed-case symbol as a domain value, in a rule and from Ruby;
  an upper-case letter outside a symbol still refused; a dump read back.
* **`symbol`, `is_symbol`:** a lower-case, a mixed-case and a
  capitalised spelling; the empty string, a leading digit and a space,
  each as a `Failure` and as `0`; a guarded call giving no failure;
  `symbol(string(x))`; a head joining a domain.
* **R23, R57:** a facts source and `with` each stating a row of a
  rules-stated and of a derived relation; `without` of a row a rules
  source states refused; `without` of a row an edit added to such a
  relation accepted; a row already stated refused.

One property test, paired with a seeded failure: for generated programs
and added rows, the check of `db.with(rows)` equals the check of the
program with those rows as its last facts, in rows and in findings
apart from the added rows' locations, with additions that reach a
negated atom, an aggregate, a closed domain and a relation with a
parent. The seeded failure reuses a node that reads the edited relation.

## 8. Order of work

Five packages, each one reviewed commit with its LANGUAGE.md rules, its
spec cases and the matching edits to design.md:

1. Symbols (section 4), then `symbol` and `is_symbol`, which need the
   spelling.
2. Statements for any relation (section 6), with the property test.
3. Constants (section 3), after E2 where it can run.
4. References (section 2) and the public schema interface.

5. Keys over several references (section 2.4) and the key of a parent
   (section 2.2), with R15, R17, R63 and decision 34 of LANGUAGE.md,
   after E3 where it can run. The regression cases of section 7 come
   first and fail on the tree before the change: the narrower-domain
   cases, of one column and of two, give their unanswerable `Missing`
   findings, and the wider parent with no clause builds. Parents in Strata's own spec cases and examples that lack a
   key gain the clause in the same commit.

The second and third are independent of the first; the fourth reshapes
the declarations the third reads, and the fifth changes two of the
fourth's rules.
