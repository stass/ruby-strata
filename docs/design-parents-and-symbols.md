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
* **Several parents for one relation, and parent columns other than the
  first k.** No table uses either; one parent on a column prefix keeps
  the nesting a forest a consumer walks without choices.
* **A string-joining aggregate, several constraints under one label, a
  tabular fact form and prose on a constraint.** Each is a separate
  decision with no table depending on it.

## 2. References

### 2.1 One concept for domains and parents

A *reference* of a relation is a list of its columns and a *target*
relation: the columns' values, taken together, must be the first
columns' values of some row of the target. A relation has two sources
of references:

* each column typed by a domain (R13) is a reference of that one column
  to the domain;
* a parent clause is a reference of the relation's first k columns to
  its parent.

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
`r` the relation's *parent*: a reference (R13) of c1 to ck to `r`.
Building the program raises `ProgramError` when: a declaration has two
parent clauses; `r` is not a declared relation; c1 to ck are not the
declaration's first k columns in declaration order; k exceeds the number
of columns of `r`; the base type of some ci is not the base type of the
i-th column of `r`; or the parents lead back round to a relation
already passed, a relation that is its own parent included.

`in` is an ordinary name outside a clause (R4). A one-column parent may
stand beside a domain type on the same column: the type gives the
column's base type and the values the domain allows, the parent the
values the relation nests under and its place in the nesting. R63
compares base types only, so neither set need lie in the other; a row's
value must be in both (R20).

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

### 2.4 R15, R17, R18: a key ranges over a reference

R15 allows `some` and `one` with a key when the key's columns are
exactly the columns of one of the relation's references. R17 then
requires, for each distinct combination of the target's first values,
at least one row holding it in the key's columns; each combination
without one gives a `Missing` whose `key` maps the key's columns, in
the clause's order, to the combination. For a domain column this is
today's rule, word for word.

When two references have the key's columns, which happens only for a
one-column parent on a domain-typed column, the key ranges over the
parent, whatever the domain holds. The parent says which values the
relation nests under, the domain only which values its column allows,
and R63 compares base types only, so the parent may hold values the
domain lacks. Under `some` over the column such a value cannot be
satisfied: without a row it gives a `Missing`, and a row holding it is
`Dangling` from the domain. Both references stay in the relation's
list, so each still reports its own `Dangling` (section 2.3); R15
states that the key takes the parent's, rather than leaving the choice
to the list's order.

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
* **R21.** Blocks are unchanged.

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
* `lib/strata/evaluator.rb`, `lib/strata/findings.rb`: where a node's
  relations are checked against their declarations, one pass over the
  relation's rows probes, for each reference, a set of the target's
  first-k projections, and each `some` key is one pass over that set
  probing the relation. Both are linear in the rows and, like the
  `lone` checks, count no step (R60). The findings of one row share its
  row value and sort key.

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
  with a missing key, a duplicate key, and neither; a one-column parent
  narrower than the column's domain, where `one per c` ranges over the
  parent; a three-level chain; a parent in the relation's own node; a
  relation skipped under an unclean parent; each `ProgramError` of R63
  and of the key rule; the interface members of section 2.6.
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

Four packages, each one reviewed commit with its LANGUAGE.md rules, its
spec cases and the matching edits to design.md:

1. Symbols (section 4), then `symbol` and `is_symbol`, which need the
   spelling.
2. Statements for any relation (section 6), with the property test.
3. Constants (section 3), after E2 where it can run.
4. References (section 2) and the public schema interface.

The second and third are independent of the first; the fourth comes
last because it is the largest and reshapes the declarations the third
reads.
