# Edits from facts text, and a joining aggregate

This document designs two additions to Strata that a second user's
converted tables ask for: an edit that reads its rows from facts text
and locates them there, and an aggregate that joins text in order. It
extends [the design](design.md) and follows
[design-parents-and-symbols.md](design-parents-and-symbols.md), whose
sections on edits (6) and on what was left out (1) it builds on.
[LANGUAGE.md](../LANGUAGE.md) holds the rules and wins where the two
disagree. Rule numbers R64 and R65 are new; every other number is a
rule of the reference that changes.

## 1. The additions and the idea behind each

| Idea | Completes | Rules |
|---|---|---|
| An edit adds stated rows; where they come from, Ruby objects or facts text, decides only their locations | `with`, which takes rows built in Ruby and locates them at the call | R64, R51, R52, R55 |
| A fold whose result is text: the folded values' texts in R11 order with a separator between | the aggregates, which fold to an integer or to one of the values | R65, R4, R27, R30, R39, R41, R42, R43 |

Left out, each for want of a use:

* **`without` and `replace` from text.** Section 2.5 gives the reason.
* **A separator that is an expression.** Section 3.4.
* **`join(w by k, sep)`**, joining w in the order of another variable.
  Neither of the second user's two joins needs it (section 3.6).
* **Joining integers.** Their R11 order is numeric and their text has a
  base (R61) that an expression's value does not carry; no table joins
  them.

## 2. Edits from facts text

### 2.1 The need

A negative test adds a few rows to a checked database and expects one
finding (design.md section 5.6). The second user keeps such rows as
facts text. To add them it must build each row in Ruby from the text,
and the findings then point at the Ruby line of the `with` call,
column 0, the same place for every row of the edit, where the reader
wants the line of the fact that is wrong.

A facts source already does what is wanted: it reads facts text, states
its rows and locates each at `name:line:column` (R51). But a facts
source is given when a database is built, so adding one means building
the database again and evaluating every node, where an edit evaluates
only what the added rows reach (design.md section 6.2).

### 2.2 What the code does

`Database#with`, `#without` and `#replace`
(`lib/strata/database.rb:66-68`) take the location of their Ruby caller
with `caller_locations` and pass it, with the rows, to `Database#edit`
(lines 108-128). `edit` turns each row into its key, relation and
values, through R56's check (`key`, lines 141-146), refuses the edits
R55 and R57 refuse, and makes one `Stated` for each added row, all at
the caller's file and line, column 0, with the source position
`sources.size + @edits` (`edit_source`, line 169).

`Database.build` (lines 41-47) reads its sources by another path:
`Source.from_texts` checks the texts and their names
(`lib/strata/source.rb:32-36`), `FactReader.read` reads plain facts and
blocks, `Parser` reads any source the reader gives up on and raises the
error the language asks for, and `Facts#call`
(`lib/strata/program.rb:123-148`) checks each fact against the
declarations and gives a `Stated` located at the fact's relation name.

Both paths end in the same value, a list of `Stated`: a relation, the
values in column order and a location.

### 2.3 The construction

An edit is a list of stated rows to add and a list of keys to remove.
`with` gets its stated rows from one of two places:

* **Rows built in Ruby**, each checked by R56 and located at the call;
* **facts text**, read as a facts source is read, each row located
  where its fact is written.

Everything after that is the edit as it is: the same refusals, the
same statement order (R22), the same reuse of earlier checks. Nothing
downstream of the list knows which of the two made it, so R55's
equality, the check of the edited database equals that of a database
stating the same rows from the start, holds of a text edit with no new
argument, and holds more strongly: for a database no edit has made, the
locations are equal as well (section 2.9).

The text is read by the code that reads a facts source, not by a
second reader: the three steps of `Database.build` that turn sources
into stated rows become one function that `build` and `with` both
call. So a text edit accepts exactly what a facts source accepts,
blocks (R21) included, and refuses it with the same error at the same
place.

### 2.4 The rules

**R64. Edits from text.** `db.with(text: t, name: n)` is a database
that also states the rows the facts text t states, read as a facts
source is read (R2, R19, R21, R23). Each row is located at its fact, at
`n:line:column` (R51); n names the text as `name:` names a text given
to a database, and is `(text)` when not given. `text:` is one String
or a list of Strings and `name:` one String or a list as long, as for a
database (R51); the texts are read in the order given. It is an edit
like any other (R55, R57): the receiver is unchanged, the rows count as
statements after every source and every earlier edit (R22), and an
edit that changes nothing raises `RowError`, which here is a text that
states no row, a fact stating a row the database already states, and a
row the texts state twice. `with` takes rows or text, never both in one
call: rows together with `text:`, and `name:` without `text:`, raise
`ValueError`. `without` and `replace` take rows only.

Changes to existing rules:

* **R51.** "A row added by an edit is located at the file and line of
  the Ruby call that added it, column 0" is said of a row given as a
  Ruby object; a row an edit reads from text is located at its fact,
  like a facts source's. The sentence on `name:` covers the texts of an
  edit too. A `RowError` for a fact of a text edit carries that fact's
  location; every other `RowError` carries none.
* **R52.** Each text of an edit orders as a source of its own, after
  every source and every earlier edit and in the order given, and its
  rows' findings order within it by line and column, as a source's do.
  The rows of an edit given as Ruby objects share the call's location,
  as they do.
* **R55.** `with` takes rows or text (R64).
* **Errors.** `ParseError`, `ProgramError`, `SourceError` and
  `LimitError` add "an edit from text" to what raises them, and
  `ValueError` adds the two refusals above.

R22 is unchanged. Its order, rules sources, facts sources, then "rows
added by edits, edit by edit in the order the edits were made", already
places a text edit's rows; within one text they count in text order, as
R22 says of any source.

**Rows or text, not both.** Rows and text in one call would share one
source position while lying in two files, the Ruby file and the text,
so their findings would interleave by line number across the two.
`db.with(row).with(text: t)` says the same in two edits, each with a
position of its own.

### 2.5 `without` takes rows only

Only an added row can have a finding, so only an added row needs a
location. A removed row leaves the database; nothing the check reports
is located at it. Text for `without` would therefore buy only a second
way to write a row that the caller already holds, since a test removes
a row it has read from the database (`db.fetch(...)`, design.md section
5.6), and it would cost a second meaning for facts text: text that
names rows to remove instead of stating them, with a block's inner
facts and a fact written twice each needing a rule of their own.
`replace(old, new)` with a text for `new` is `db.without(old).with(text:
...)`, two edits where `replace` is one; the difference is one source
position and no finding.

### 2.6 Errors and their locations

A text edit raises what building a database from the same text raises,
at the same location, and then what an edit raises. In R46's stages:

| Stage | Error | Located at |
|---|---|---|
| The arguments | `ValueError`: rows with `text:`; `name:` without `text:`; a `name:` that is no String and no list of Strings as long as the texts | nowhere; `value` is the argument |
| Reading | `SourceError`: a text that is not UTF-8, holds NUL or is too long (R1) | the text by name, and the first bad byte where there is one |
| Parsing | `ParseError`: anything outside the fact grammar (R2, R19, R21); it wins over the `LimitError` of a string too long (R8) or of a block nested more than 32 deep (R59) | the first token that does not fit, `n:line:column`; the `LimitError`, the string or the 33rd head's relation name |
| The declarations | `ProgramError`: an undeclared relation, an unknown, missing or repeated column, an inner fact giving a column it takes from its head (R19, R21: under its parent's head the columns its parent clause names, by the mapping of docs/design-labels-blocks-and-text.md section 5.3, else its first column) | the fact |
| The edit | `RowError`: a text stating no row; a fact stating a row already stated; a row stated twice by the texts (R55) | the fact, for a row stated twice the second fact; a text stating no row is named, with no line |

A row's values need no check of R56: a constant of the fact grammar is
a Strata value. A value of the wrong base type for its column, or
outside its interval, is accepted and becomes a `Misfit` located at the
fact (R20), as in a facts source.

A row given to an edit as a Ruby object keeps `RowError` without a
location. The exception's backtrace already names the call, which is
all the location an added Ruby row has; a fact in a text has a line
that nothing else reports.

A text edit that fails leaves the receiver as it was, as every edit
does: nothing is built before the last check passes. A database is
frozen and an edit shares no mutable state with its receiver, so text
edits of one database from several threads need no coordination, as
edits by rows need none.

### 2.7 The interface

```ruby
db.with(row, ...)                 # rows built in Ruby, located at this call
db.with(text: facts)              # rows read from text, located "(text):line:column"
db.with(text: facts, name: "cases/two_owners.facts")
db.with(text: [a, b], name: ["a.facts", "b.facts"])
```

`name:` is a label for locations and is never opened as a file (R51:
"`name:` names texts only, never files"). `Database#sources` is
unchanged by an edit: it lists the sources the database was built
from, and an edit's text is not one of them.

A negative test then reads

```ruby
def test_a_second_owner_is_rejected
  added = DB.with(text: <<~FACTS, name: "two_owners")
    owner(unit: :disk, name: "second").
  FACTS
  assert_findings(added) do
    _1 in [Strata::Duplicate[relation: :owner, key: { unit: :disk }]]
  end
end
```

and a `Misfit` or `Dangling` of the added row prints as
`two_owners:1:1: ...`.

### 2.8 Implementation

* `lib/strata/database.rb:41-47`: the steps from sources to stated rows
  (`FactReader.read`, else `Parser.parse` and `Facts.of`, then
  `Facts#call`) become one private function taking the program and
  numbered sources. `build` calls it with its sources numbered from
  `program.sources.size`; `with` calls it with
  `Source.from_texts(text, name:)` numbered from `edit_source` (line
  169).
* `lib/strata/database.rb:66`: `with(*rows, text: nil, name: nil)`
  refuses the two argument mixes, then hands `edit` its added rows as
  `Stated` values: for Ruby rows `key(row)` at the call's location, for
  text the function above. `name: nil` stands for "not given", so that
  a name without a text can be told from the default; with a text it
  becomes `Source::TEXT_NAME`.
* `lib/strata/database.rb:108-128`: `edit` takes `Stated` values to add
  where it takes rows and a call, and builds no location itself. The
  refusals of lines 121-122 pass the fact's location for a text row.
  `@edits` counts source positions taken, one for an edit by rows and
  one for each text, so `edit_source` stays "after every source and
  every earlier edit" (lines 21 and 167-169).
* `lib/strata/errors.rb:66-74`: `RowError` takes an optional `at:` and
  passes it to `Error`, which already prints a location before the
  text (lines 32-38).
* `lib/strata/evaluator.rb:457-462` sorts findings by the location's
  source position, line and column and needs no change.
* `test/spec/case.rb`: an edit of a case may be
  `[:with, { text: String, name: String }]`, `name:` optional.

### 2.9 Tests

Spec cases, each expectation written from R64 and the rules it changes:

* **R64:** a text edit adding one row, and a block with two inner
  facts, checked as stated rows; the receiver unchanged; a row of a
  relation the rules state and of one a rule derives (R23); `text:` as
  a list with one name for all and with a name for each; a text stating
  no row, a fact restating a row of a rules source, of a facts source
  and of an earlier edit, and one row stated by two facts of the text,
  each a `RowError` at the stage `:edit`, located at the fact (the
  second, for the row stated twice); rows with `text:` and `name:`
  without `text:`, each a `ValueError`; a row a text edit added,
  removed by `without` with the row as a Ruby object.
* **R51:** a `Misfit` of a text edit's row located at its fact's line
  and column, on the third line of the text and after leading spaces;
  the inner fact of a block located at its own relation name; a
  `ParseError` at the first token that does not fit and a
  `ProgramError` at the fact, both inside the text; a `ParseError`
  winning over a `ProgramError` earlier in the same text (R46).
* **R52:** two misfit rows of one text edit, written in the order that
  is not R11's, reported in text order (rows of an edit by Ruby objects
  report in R11 order, so the expectation tells the two apart);
  findings of a facts source, an edit by rows and a text edit in that
  order; two texts of one edit in the order given.
* **R22:** a text edit after an edit by rows after a facts source: the
  statement order is unchanged.

Tests of the file name and of the source position, which the case
format does not carry, are in `test/test_strata_edit.rb`: the name
given, the default `(text)`, a name whose bytes are kept as given, and
`Database#sources` unchanged.

One property test, paired with a seeded failure. For generated
programs, facts texts and one more facts text t whose rows are new and
distinct, the report of `program.database(text: texts, name:
names).with(text: t, name: n)` equals the report of
`program.database(text: [*texts, t], name: [*names, n])`: the same
findings in the same order with the same locations, file, line, column
and source position, and the same skipped names. This is R55's
equality without its exception for locations, and it holds because a
text edit of a database no edit has made takes the source position the
text would have as the last facts source. The seeded failure locates a
text edit's rows at the Ruby call, as rows given as objects are; the
property then fails on the first generated case with a finding at an
added row.

## 3. `join`

### 3.1 The need

The second user's generator writes two lists as text:

* a team's member names, symbols, joined with `", "` in name order;
* a menu's choices, strings already in quotes, joined with `" | "` in
  the order of the quoted texts.

Each is a fold over the rows of one relation for one value of another:
the shape of an aggregate. `count`, `sum`, `min` and `max` fold to an
integer or to one of the folded values, and `cat` (R37) concatenates a
fixed number of arguments. With them alone a program can count a team's
members and name its least but not write them all on one line, and the
list would be assembled in Ruby from a query's answers, outside the
rules that otherwise decide what is generated.

### 3.2 What the code does

An aggregate is `Syntax::Aggregate` with `result`, `kind`, `of` and
`body` (`lib/strata/syntax.rb`). The parser recognises one by looking
ahead from `v =` (`aggregate_ahead?`, `lib/strata/parser.rb`) and reads
`kind`, an optional `(x)` and the braces (`aggregate`, `aggregated`).
The checker gives the result its type (`aggregate_type`,
`lib/strata/checker.rb`) and requires x to be local
(`shared_results_are_outer`). The plan runs the braces once for each
combination of the shared variables' values and feeds each solution's
x to a `Fold` (`fold` and `Fold`, `lib/strata/plan.rb`), whose `result`
is a value, a `Failed` (a `sum` out of range) or `EMPTY` (a `min` or
`max` of nothing).

### 3.3 The construction

`join` is one more kind of fold, and everything an aggregate already is
applies to it unchanged: where it may stand (R41), which variables are
shared and local (R42), what a solution is and that solutions, not
distinct values, are folded (R43), stratification (R45), steps (R60),
and how a failing fold fails its binding (R40). What `join` adds is its
own three answers: what it folds to, what it gives for no solutions,
and when it fails.

The result does not depend on the order in which solutions are found.
The fold collects the values and orders them by R11 when it gives its
result, so the order of statements and of literals changes nothing
(R46), and equal values, which no order can tell apart, need no
tie-break.

### 3.4 The rules

**R65. `join`.** `s = join(w, sep) { body }` is an aggregate (R41). w
is a variable local to the braces and bound by a positive atom inside
them (R42), of base type string or symbol; `sep` is a string literal
(R8), which may be empty. The result is a string: the texts of w over
the braces' solutions (R43), in the R11 order of w's values, with `sep`
between each two. The text of a string is the string and the text of a
symbol its name without the colon, as `string` gives it (R37). Each
solution contributes, so a value two solutions give appears twice. Over
one solution the result is that value's text; over no solutions it is
`""`. A result over 65,536 bytes fails (R39): the `Failure` names the
operation `:join`, and its `operands` are a one-element list holding
the number of bytes the result would have.

```
relation team(name: symbol).
relation team_member(team: team, member: symbol).
relation team_line(team: team, members: string).

team_line(team:, members:) if
    team(name: team),
    members = join(m, ", ") { team_member(team:, member: m) }.
```

With `team_member` rows `(:red, :Frames)`, `(:red, :args)` and
`(:red, :Locals)`, and a team `:blue` with no member, `team_line`
holds `(:blue, "")` and `(:red, "Frames, Locals, args")`: R11 orders
symbols by the code points of their names, an upper-case letter before
every lower-case one.

Changes to existing rules:

* **R4.** `join` joins `count`, `sum`, `min` and `max` among the words
  that are ordinary names outside the place that gives them a meaning.
* **R41.** The forms gain `v = join(w, sep) { body }`. After `v =
  join(` the parser reads a `join`: a variable, a comma, a string
  literal, `)` and `{`, and anything else there raises `ParseError` at
  the first token that does not fit. No function is named `join` (R38),
  so no expression begins that way.
* **R27.** The scope of a variable local to an aggregate includes the
  w of its `join(w, sep)`, as it includes the x of `sum(x)`.
* **R42.** The w of `join(w, sep)` must be local and bound by a
  positive atom inside the braces, as the x of `sum(x)` must;
  otherwise `ProgramError`.
* **R43.** `join` gives a string and needs a string or symbol w; an
  integer w raises `ProgramError`.
* **R39.** The failing operations gain a `join` whose result is over
  65,536 bytes, and the operations a `Failure` names gain `:join`.
* **R30.** A variable bound by a `join` is a string. The separator
  stands for no column.

**The separator is a constant.** A fold has one separator, so an
expression there could read only shared variables, and would be
evaluated once for each outer binding beside the fold: a second thing
that can fail in the aggregate, a second input to the result the fold
keeps for each combination of shared values, and a typing rule, for a
text that both uses write as a literal. A program that needs two
separators writes two joins.

**Symbols and strings.** A symbol is joined as its name. R11 orders
symbols by the code points of their names and strings by their code
points, so joining symbols gives what joining `string` of them would,
in the same order, and a program need not convert first. Because a
value of the wrong base type binds no variable (R20), the values of one
`join` are all strings or all symbols and R11 never compares across
types here.

**Solutions, not distinct values.** R43 says of every fold that it
"counts solutions, not distinct values", and `join` follows it: a
second rule for one aggregate would make `count` and `join` of the same
braces disagree about how many things there are. The consequence is
the one `sum` has. Braces with one solution for each value give each
value once; braces that reach a value by two rows, such as a relation
with a further column, repeat it. A program wanting each value once
folds over a relation that holds each once, deriving it by a rule if
the tables do not state it.

**No solutions give `""`.** `count` and `sum` have a value for no
solutions, `0`, the value that adding nothing leaves; `min` and `max`
have none, since there is no least of nothing, and drop the binding.
Joining nothing leaves the empty text, as `cat` of no characters would,
so `join` sides with `count` and `sum`. The other choice would drop the
row of every team that has no member from a rule that writes one line
for each team, silently, which is the worse failure for a generator:
a line missing from the output where an empty list was meant. A rule
that wants no row for an empty list says so, with the atom outside the
braces or `n = count { ... }, n > 0`; it cannot test `s != ""`, which
is also the join of one empty string.

**The limit.** A string is at most 65,536 bytes (R10), and `join` can
exceed that as `cat` and `string` can, so it fails as they do. `cat`'s
`Failure` lists its operands; a `join`'s operands are the values that
were too long to join, so the finding gives the one number that says
what happened, the size the result would have had, as `sum` gives its
exact total. The size is the bytes of the texts plus the separator's
bytes for each value after the first.

### 3.5 Implementation

* `lib/strata/parser.rb`: `aggregate_ahead?` is also true of
  `name = join (`. `aggregated` reads, for `join`, the variable, a comma
  and the separator, which `string_constant` reads and which is a
  `ParseError` at its token when it is not a string literal, before `)`.
* `lib/strata/syntax.rb`: `Aggregate` gains `separator`, a `Const`,
  `nil` for the other kinds, and prints `join(w, "sep")` with the
  literal written as R8 reads it; `head`, the part between `=` and the
  braces, serves the printer and the checker's messages. The node is
  part of the statements a caller may build (design.md section 5.7), so
  the member comes last and defaults to `nil`, and existing callers,
  positional ones included, are unaffected.
* `lib/strata/checker.rb`: `aggregate_type` gives `:string` for `join`
  and refuses a w that is neither string nor symbol. The checks that w
  is local (`shared_results_are_outer`) and bound inside
  (`locals_bound`) read `of` and cover `join` as they stand.
* `lib/strata/plan.rb`: `fold` passes the separator's text to `Fold`.
  `Fold` keeps the values of a `join` and the bytes they and their
  separators come to; `result` gives a `Failed` with that number when
  it passes `Expressions::MAX_STRING`, and otherwise the values sorted,
  turned to text and joined, as a UTF-8 string (R10) even when empty or
  all ASCII. Once the bytes pass the limit the fold stops keeping values
  and only counts, so a join that runs away holds no more text than a
  result may have. A value that adds no byte, an empty text with an
  empty separator, changes no result and is not kept, so every kept
  value but the first adds a byte: the buffer holds at most one entry
  per byte of the result, plus one. The fold still evaluates and
  charges every solution (R60).
* `lib/strata/findings.rb`: `Failure#message` prints an integer operand
  as it stands, as it already does for `sum`.

Sorting uses the comparison `min` and `max` use (`<=>` on the values):
Ruby compares UTF-8 strings and symbols by bytes, which is code-point
order.

### 3.6 The two uses

The first use is the example of section 3.4.

The second joins a menu's choices as its tables hold them, each
already in quotes, and orders them by that quoted text, as the second
user's output already does. `join` orders by the
values it joins, so joining the quoted values gives that order and that
text:

```
menu_line(menu:, choices:) if
    menu(name: menu),
    choices = join(q, " | ") { choice(menu:, quoted: q) }.
```

The order is the quoted text's, which is not always the bare value's:
`"a"` (the letter in quotes) sorts after `"a b"`, because the closing
quote, U+0022, is greater than the space. It is the order the second
user's output has, so neither use needs a join in the order of another
variable.

### 3.7 Tests

Spec cases, each expectation written from R65 and the rules it changes:

* **R65, the result:** symbols joined with `", "`, stated in an order
  that is not R11's, among them names differing only in case; strings
  joined with `" | "`, among them one that is a prefix of another and
  one holding a character beyond ASCII; the quoted strings `"a"` and
  `"a b"` of section 3.6, joined `"a b"` first; one solution, with no
  separator; no solutions, giving `""` and a row; an empty separator;
  an empty string among the values; a value reached by two solutions,
  appearing twice; a shared variable, giving one join for each of its
  values; a result variable bound by an atom, where the aggregate tests
  equality (R41); a `join` in a constraint and in a query.
* **R65, the limit:** a result of exactly 65,536 bytes, derived; one of
  65,537 bytes, a `Failure` with operation `:join` and operands
  `[65537]`, the separators' bytes counted and a separator beyond ASCII
  counted in bytes; a failing `join` beside a false literal, dropped
  without a finding (R40).
* **R41, R42, R43:** a separator that is a variable, an integer, a
  symbol, and an expression, each a `ParseError` at that token; a
  `join` in a head, inside an expression and inside another
  aggregate's braces, each a `ParseError`; `join(w, ", ")` with no
  braces, a `ParseError`; an integer w, a w that also occurs outside
  the braces, and a w no positive atom inside binds, each a
  `ProgramError`; a result variable of another base type, a
  `ProgramError` (R30).
* **R4:** a relation, a column and a variable named `join`.
* **R46:** the same program with its facts and the literals of its
  braces in another order, giving the same rows.
* **Printing:** a `join` whose separator holds a quote and a backslash,
  printed by `Syntax.print` and read back to the same statement.

One property test, paired with a seeded failure. For generated lists of
strings, and of symbols, with repeats, and a generated separator, each
list stated as rows carrying a distinct second column so that repeats
are distinct rows, the engine's `join` equals a reference written in
the test without the engine's order: the list sorted by comparing code
point arrays, turned to text and joined; or the `Failure` with the
reference's byte count when that passes 65,536. The property also
states the rows in two orders and requires equal results. The seeded
failure is a fold that joins in the order solutions arrive; the
property fails on the first generated list not stated in order.

## 4. Concurrency and failure

Neither addition has state of its own. A text edit builds a new frozen
database and shares only frozen values with its receiver. A `join`
keeps its values inside one fold of one check; a failing inner binding
abandons the fold as it does for every aggregate, and the result is
kept for the rest of the check with the other folds' (R43), under the
same key.

## 5. Order of work

Two packages, independent of each other and of package 5 of
[design-parents-and-symbols.md](design-parents-and-symbols.md) section
8. Each is one reviewed commit with its LANGUAGE.md rules, its entry
in "Decisions made here", its spec cases and the matching edits to
design.md (sections 4, 5.6 and 5.9).

1. **Edits from text** (section 2). First the function that `build`
   and `with` share, with no change of behaviour and the existing
   suite as its test; then `with(text:, name:)`, the located
   `RowError`, the spec cases and the property test with its seeded
   failure.
2. **`join`** (section 3): parser and printer, checker, fold, then the
   spec cases and the property test with its seeded failure.
