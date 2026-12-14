# Strata: a Datalog engine in Ruby

Strata is a stratified Datalog engine written in Ruby and run in the
process that uses it. It has its own small language, designed so that a
row is the same thing in a rules file and in Ruby: a set of named, typed
columns. Its specification is the language reference,
[LANGUAGE.md](../LANGUAGE.md), which wins where it and this document
disagree.

Five additions a second user needs (a declared parent for a relation,
constants checked against the values their columns can hold, symbols
with upper-case letters, `symbol` and `is_symbol`, and rows added to
any relation)
are designed in [design-parents-and-symbols.md](design-parents-and-symbols.md).

Two more that its converted tables ask for (an edit that reads its rows
from facts text and locates them there, and a `join` aggregate that
writes folded text in order) are designed in
[design-join-and-named-edits.md](design-join-and-named-edits.md).

Several constraints under one label, a folded text block, the text
functions `replace` and `capital`, parent clauses over any columns of
a declaration, and blocks that take their parent's key and nest, with
the reasons an ordinal column, a row-producing `split` and a
statements-only mark are left out, are designed in
[design-labels-blocks-and-text.md](design-labels-blocks-and-text.md).

The engine is named Strata (section 11). Everything this document says
about Strata's own speed and size is **provisional** until its first
user's experiment E1 (section 1) has measured it; each such value says
so, and says what happens if E1 does not confirm it.

## 1. Origin and first user

Strata was designed inside lispm-unkernel, an emulated MIT CADR Lisp
Machine whose hardware and layout facts are kept as Datalog "profile
tables". There they are checked by awklog, an interpreter in portable
AWK that the Ruby loaders run as a subprocess. lispm-unkernel is
Strata's first user: it vendors Strata at a pinned commit, and it owns
everything about its own tables, including experiment E1, which decides
whether Strata replaces awklog there (the loaders' models equal the
awklog arrangement's, the generated headers stay byte-identical, each
column is named once, no negative test case starts a process, and
neither loads nor negative suites are slower than awklog's), and the
port of its tables: `devices` and `layout` within E1, the rest after it.
Its `docs/profile-datalog.md` describes the tables; [the origin
brief](handoff.md) records what Strata was asked to provide.

The costs that started Strata sit at the seam between the two
languages, and they shape its goals (section 2):

* **A process and a text export per load**: 0.37 s to 2.2 s per table.
* **Every column is named three times**: in the facts, in the
  declaration and in the loader's column list.
* **Negative tests edit facts as text and spawn a process per case**:
  the device table's 61 cases take 58 s of CPU.
* **Violations are text on standard error**, matched by label, so a case
  whose edit also breaks something else still passes.
* **Facts are positional**: a rule that reads two columns of a
  nine-column fact writes seven `_`.

The work itself is small. One awklog run per table, with `documents.dl`
and `rules/metadata.dl`, under BWK awk 20200816 on the development
machine (`awklog -v`):

| Table | Facts | Rules | Constraints | Declarations | Derived rows | Cells | Steps | Wall |
|---|---|---|---|---|---|---|---|---|
| `devices` | 1,084 | 33 | 56 | 60 | 1,095 | 6,235 | 20,107 | 0.73 s |
| `layout` | 970 | 71 | 115 | 109 | 1,131 | 6,914 | 17,024 | 0.66 s |
| `cadr` | 2,462 | 45 | 117 | 89 | 3,380 | 17,760 | 68,329 | 2.01 s |

A step is one candidate row a join examines; a cell is one stored row or
index key. The whole profile is 7,610 facts, 503 declarations, 607
constraints (all labelled), 351 negations and about 2,500 lines of rules.
The rules use little of awklog's language: twelve functions (`substr`
29 times, `shl` 16, `length` 13, then `cat`, `shr`, `lower`, `index`,
`upper`, `oct`, `band`, and `min` and `max` of two values) and four
aggregates (`count`, `max`, `sum`,
`min`); no query inside a file, no unlabelled constraint and no
undeclared stated relation.

The examples in this document use the device table.

## 2. Goals and non-goals

Goals:

1. Remove each cost of section 1: a loader reads checked rows as Ruby
   values in its own process; a column is named once; a negative test is
   an in-memory edit of one row and an assertion on the exact list of
   findings; a finding is a value.
2. The language fits in one reference document, and every rule of that
   document has a test.
3. A mistake fails loudly and safely (section 7.4): a runaway rule stops
   with an error naming it, no input overflows Ruby's stack, and no text
   in a table is ever evaluated as Ruby.

Non-goals:

* **Bounding resources against adversarial programs or data.** Rules and
  facts are their users' own reviewed files, and someone able to commit
  a hostile `.dl` file could as easily commit hostile Ruby, so resource
  accounting inside the engine buys no protection. The limits of section
  7.4 detect mistakes; untrusted input runs under operating-system
  limits.
* **Compatibility with awklog or any other Datalog.** Strata keeps what
  its users need (stratified negation, typed declarations with `one`,
  `lone` and `some per`, labelled constraints, aggregates, exact
  integers) and leaves out the rest. Files are not interchangeable.
* A builder DSL for rules (section 5.7), and host functions: a rule
  cannot call Ruby. A check that needs Ruby runs in Ruby on the checked
  model, as the checks against `io.json` and the state contract do.
* Incremental maintenance of derived rows. An edited database evaluates
  again what reads the edit and shares the rest (section 6.2).
* Floating point, compound terms, optional columns (an optional
  attribute is a relation of its own: absent means no row), and scale
  beyond tens of thousands of facts and hundreds of rules.

## 3. The central construction

Two decisions carry the design.

**A relation is declared once, and its row is one thing everywhere.** A
declaration names the relation's columns and their types. From it the
engine produces a row class, a Ruby `Data` with those columns as members.
A fact in a file, a row a rule derives, a row a loader reads, a row a
test edits and a row a finding quotes are all instances of it:

```
register(id: :reg_mouse_y, device: :iob, name: :mouse_y, address: 0o764104, width: 16).
```

```ruby
Register.new(id: :reg_mouse_y, device: :iob, name: :mouse_y, address: 0o764104, width: 16)
```

Values are written as Ruby writes them, and columns are always named.
There are no positional arguments, no relations without a declaration and
no two relations of one name.

**A database is an immutable value, and everything else is a function of
it.** A program (declarations, rules, constraints) plus a set of stated
rows is a database. Its derived rows and its findings are computed from
it and from nothing else. An edit returns a new database.

| Requirement | How it follows |
|---|---|
| a column named once | the declaration is the schema, the row class and the loader's column list |
| no export to parse | rows are Ruby values in the same process |
| negative tests | `db.replace(row, row.with(width: 0))` is a new database; the base is untouched and shared |
| structured findings | a finding holds the rows that break a check, as row values |
| total static typing | every relation is declared, so every variable has a type before anything runs; comparing a symbol with an integer is an error in the program, not a runtime surprise |
| no warnings, no strictness flags | a misspelt relation or column is an unknown name, which is an error; there is no "undefined relation is empty" case to warn about |
| negation needs no wildcard rule | an atom names only the columns it reads, so `not register_io(register: id)` means "no row with this register" |

## 4. The language

The full reference is a document of its own beside the library (section
12), written before the engine; this section states the shape. A program
is a sequence of statements, each ended by `.` (a block by `}`); `#`
starts a comment. The reserved words are `if`, `not` and `mod`;
`relation` and `forbid` begin a declaration or a constraint only at the
start of a statement and followed by a name, and are ordinary names
anywhere else, since five tables have a column called `relation`. The
example is cut down from the device table's rules.

```
relation bus(name: symbol).
bus(name: :xbus).
bus(name: :unibus).

relation device(name: symbol, bus: bus).
relation register(id: symbol, device: device, name: symbol,
                  address: 0o0..0o77777777, width: 1..32) lone per id.
relation register_last(register: register, address: 0o0..0o77777777)
    lone per register.
relation register_range(register: register, first: integer, last: integer)
    one per register.
relation devs_field(device: device, ordinal: 0..255, count: 1..65536)
    lone per (device, ordinal).

register_range(register: id, first: address, last: address) if
    register(id:, address:), not register_last(register: id).
register_range(register: id, first:, last:) if
    register(id:, address: first), register_last(register: id, address: last).

forbid register_backwards if
    register_range(register:, first:, last:), last < first.
forbid devs_odd if
    device(name:), words = sum(count) { devs_field(device: name, count:) },
    words mod 2 != 0.
```

**Declarations.** `relation name(column: type, ...) clauses.` A type is
`integer`, an interval `lo..hi`, `symbol`, `string`, or the name of a
relation, a domain: the column then holds only values of that relation's
first column. Such a column is a *reference* to its domain: a list of
columns whose values must be the first values of some row of a target
relation (R13). A parent clause `in r(c1, ..., ck)` nests the relation
under `r`: the k distinct columns it names, any of the relation's, are
a reference to `r` matched in the clause's order to `r`'s first k
columns, so a row's values in them must begin a row of its parent;
`r`'s first k columns are a declared key of `r` (`r` has exactly k
columns or a `lone` or `one` clause over them), and the parents form a
forest (R63;
[design-parents-and-symbols.md](design-parents-and-symbols.md) sections
2 and 2.2; the mapping is stated in
[design-labels-blocks-and-text.md](design-labels-blocks-and-text.md)
section 5.3). `lone per C` allows at most one row for each value of the
columns `C` (a key); `some per C` requires a row for each combination
in its range: the first values of the target of the first reference
whose columns are `C`, kept where every other reference admits them by
its longest prefix of columns within `C` (R15, section 2.4); `one per
C` is both; without `per` a clause bounds the whole relation.
Every relation a program names is declared exactly once.

**Values.** A symbol is `:name`, its name a letter of either case and
then letters, digits and underscores (`:hasOwnProperty`); a string is
`"text"`, valid UTF-8, with adjacent literals joined so prose can span lines, or a text block
between `"""` lines, raw and with its closing line's indentation removed,
for a paragraph of prose that holds quotes and backslashes, or folded
into one line, its lines trimmed and joined by spaces, when `""">`
opens it, for prose that must hold no line feed (R8); an
integer is decimal,
`0x`, `0o` or `0b`, exact, of magnitude below 2^64 (section 11, decision
2). There is no null.

**Atoms and facts.** An atom is `relation(column: term, ...)`, a term
being a constant or a variable (a lowercase name). `column:` alone is
short for `column: column`, a variable named like the column, as in a
Ruby pattern. A column left out matches any value. A fact is an atom with
a constant for every column; stated twice, it is a finding. A fact
followed by `{ ... }` in place of its `.` heads a block: each fact inside
takes from its head, when the head's relation is its parent, the
columns its parent clause names (by the mapping of
[design-labels-blocks-and-text.md](design-labels-blocks-and-text.md)
section 5.3), and otherwise the head's first column value as its own
first column, so an entry's citations and marks stand under it without
repeating its id. Blocks nest, at most 32 deep (R21, R59).

**Rules and constraints.** `head if body.` derives rows; `forbid label
if body.` states that the body never holds, under a label its findings
carry; several constraints may share one label, whose findings are
then those of each, at its own `forbid`
([design-labels-blocks-and-text.md](design-labels-blocks-and-text.md)
section 2). A body is a comma-separated list of atoms, negated atoms (`not
atom`), comparisons (`=`, `!=`, `<`, `<=`, `>`, `>=`) over expressions,
and aggregates. `x = expression` binds `x` when nothing else does. A head
argument may be an expression. Recursion is allowed; relations are sets.
A variable that occurs once in a rule is an error, since the usual cause
is a misspelt join variable that makes a silent cross product; in a
`forbid` or a query it is a column of the report or the answer.

**Expressions** are typed: integer arithmetic (`+ - * / mod`, division
truncating), the bit functions `band bor bxor shl shr` on non-negative
integers, `min` and `max` of two values of one base type, the text
functions `length cat substr index lower upper`, which count characters,
`replace capital`, which work on the pieces of a text around the
occurrences of another, found from the left without overlap,
`string hex oct`, which write a value as text, and `symbol`, which
reads a symbol from its name, with `is_symbol` testing that a text is
one; `cat` joins one or more strings. `replace(s, t, u)` puts u between
the pieces of s by t, as plain text, and `capital(s, sep)` maps the
first character of each piece of s by sep as `upper` does. The
catalogue holds what the
tables call, `bor` and `bxor` to complete `band`, the conversions a rule beyond the tables
needs to read an id's spelling or write a number in a base, and
`replace` and `capital`, from which each spelling of a snake_case name
is one expression; the tables'
two uses of awklog's `oct` report a mask in octal, which a column
declared with an octal interval does instead (section 5.7). For a name
`s = string(x)`:

```
pascal = replace(capital(s, "_"), "_", ""),        # LineWidth
camel = replace(cat(lower(substr(s, 1, 1)),
                    substr(capital(s, "_"), 2, length(s))), "_", ""),  # lineWidth
capitalised = capital(s, ""),                     # Line_width
kebab = replace(s, "_", "-")                      # line-width
```

`_` holds no upper-case letter, so each `replace` removes exactly the
separators `capital` found
([design-labels-blocks-and-text.md](design-labels-blocks-and-text.md)
section 4).

**Aggregates.** `v = count { body }`, `v = sum(x) { body }`, `min(x)`,
`max(x)`, and `join(w, sep)`, which writes the texts of a string or
symbol `w` in R11 order with the string literal `sep` between them, `""`
for none (R65). A variable that also occurs outside the braces is shared and
groups the fold. A fold runs over the body's solutions, one per
combination of matched rows, not over the distinct values of `x`, so two
fields with equal counts both add, and a `join` writes a value once for
each solution that reaches it.

**An order-only sequence.** A position that only orders its group is
stated, with gaps (10, 20, 30) so an insertion takes a free number
between its neighbours; no column is filled from the order of a
block's facts (LANGUAGE.md decision 42). Where the output prints a
dense number, a `count` derives it:

```
relation part(item: item, name: symbol, position: 1..999, title: string)
    lone per (item, name), lone per (item, position), in item(item).
relation part_number(item: item, name: symbol, n: 1..999).

part_number(item:, name:, n:) if
    part(item:, name:, position: p),
    n = count { part(item:, position: o), o <= p }.
```

With positions unique in a group, as `lone per (item, position)` makes
them, `n` runs from 1 to the group's size with no gap and no repeat.
The `count` costs steps quadratic in a group's size (R60), about 10,000
for a group of 100
([design-labels-blocks-and-text.md](design-labels-blocks-and-text.md)
section 7.1).

**Semantics.**

* *Safety and typing.* Every variable is bound by a positive atom or an
  assignment, and takes the base type (integer, symbol or string) of the
  columns that bind it. Two base types on one variable, or in one
  comparison or function, are an error in the program. Intervals and
  references (R13) are checked on rows, stated and derived. A constant that
  stands for a column (its term in an atom, its value in a head, or
  compared by `=` or `!=` with a variable filling it) is checked when the
  program is built: outside the column's interval it is an error in a
  rule, constraint or query (R30), and in a rule or constraint it must be
  a known value of a closed domain typing the column, one whose rows a
  rules source states and no rule derives (R62;
  [design-parents-and-symbols.md](design-parents-and-symbols.md)
  section 3).
* *Stratification.* A relation is complete before anything negates it or
  folds over it; one that depends on itself through `not` or an aggregate
  is an error.
* *Order.* Integers order numerically, symbols and strings by code
  point; a relation's rows order by their columns in declaration order.
  The order of statements and of body literals never changes a run's
  rows.
* *Failure.* Division by zero, a result outside the integer range, a
  bit function, `hex` or `oct` given a negative operand, a `hex` or `oct`
  width above 65,536, a `replace` with an empty pattern and a string
  longer than 65,536 bytes, a `join`'s included, are failures (section
  6.3). Literals that cannot fail run before
  those that can, so a guard such as `d != 0` protects `n / d` wherever
  it is written.

**What a file may hold.** The caller gives each source a role. A *rules*
source holds declarations, rules, constraints and facts (closed
vocabularies, base cases of recursion). A *facts* source is parsed with
the fact grammar alone and may state rows of any relation (R23), adding
to what the rules sources state and derive; only a rules source
declares, derives and forbids. What the rules sources state stays: no
edit removes it (R57), so their facts hold in every database of the
program. An edit may read the rows it adds from facts text, which is
read and checked against the declarations by the code that reads a
facts source, so it accepts the facts one accepts and raises the errors
one raises; as an edit it then refuses a row already stated or stated
twice with `RowError` (R55, R64), where a facts source reports
`Restated`. A facts row restating one is a `Restated` finding (R22), and a
domain value nothing expects shows in whatever is total over the domain
(R17). The reasons are in
[design-parents-and-symbols.md](design-parents-and-symbols.md) section 6.

## 5. The Ruby interface

The examples use the device table. The interface is plain objects and
keyword arguments; there is no block DSL and no `method_missing`.

### 5.1 Programs, databases, models

```ruby
program = Strata.program(files: ["rules/metadata.dl", "rules/devices.dl"])
db      = program.database(files: ["documents.dl", "devices.dl"])
report  = db.check     # => Strata::Report: findings, skipped, stats; never raises for bad facts
model   = db.check!    # => Strata::Model, or raises Strata::Rejected with the findings
```

| Object | Is | Built by |
|---|---|---|
| `Program` | declarations, rules and constraints: parsed, typed, stratified and planned, once | `Strata.program(files:, text:, name:, statements:)` |
| `Database` | a program and a set of stated rows | `program.database(files:, text:, name:)` |
| `Report` | the findings of a database, the names of what they caused to be skipped, and what the check counted | `db.check` |
| `Model` | every relation of a database that has no findings | `db.check!` |

All four are immutable. A model exists only for a database without
findings, so a loader never reads partly checked rows.

### 5.2 Rows

`program[:register]` is the relation (its columns, types, clauses and
source location), and `program[:register].row` its row class.
`program.relations` is the declared schema: a frozen Hash from each
relation's name to its `Relation`, in declaration order, for a consumer
that walks the declarations, such as one generating code from them.

| Member | Is |
|---|---|
| `Relation#name`, `#columns`, `#clauses`, `#parent` | the declaration; `parent` is `nil` when the relation has none (R63) |
| `Column#name`, `#type`, `#base` | the type as written (`:integer`, `:symbol`, `:string`, an `Interval` with `low` and `high`, or a `Domain` with `relation`) and the base type it leads to |
| `Clause#word`, `#key` | `:lone`, `:some` or `:one`, and the key columns, `[]` without `per` |
| `Parent#relation`, `#columns` | the parent's name and the columns c1 to ck |
| `Program#constraints` | the constraints in statement order, each giving its `label`; a label several constraints carry comes once for each |

The parent is a member of its own and not an entry of `clauses`: a
clause is a word and a key, a parent a relation and columns
([design-parents-and-symbols.md](design-parents-and-symbols.md)
section 2.6).

```ruby
Register = program[:register].row
row = Register.new(id: :reg_mouse_y, device: :iob, name: :mouse_y, address: 0o764104, width: 16)
row.width                     # => 16
row.with(width: 8)            # Data#with: a new row
row in { device: :iob }       # pattern matching, as for any Data
Register.relation.columns     # the declaration, from the class
```

A row class is `Data.define` over the column names. This and a query's
answer class (section 5.4) are the only places the engine generates
methods, and they are ordinary members (`respond_to?` holds, `members`
lists them). Two rules keep a row a
well-behaved Ruby object:

* A column named after a public method that Ruby itself gives every
  `Data` (`class`, `hash`, `with`, `to_h`), or beginning with
  `initialize`, or after a protocol Ruby's core calls implicitly
  (`to_ary`, `to_str`, `coerce`, `method_missing` and the others of
  LANGUAGE.md R14), is refused at the declaration. `Data.define(:hash)`
  otherwise builds a class whose rows silently break `Hash` and `Set`,
  and `Data.define(:initialize)` one whose rows cannot be built. The
  test asks the running Ruby, not a list: a method counts when `Data`,
  `Object`, `Kernel` or `BasicObject` owns it and its source location is
  none or `<internal:...>`, so one a library adds
  (`to_json`, `pretty_inspect`) does not, and the answer does not depend
  on what else the process has required. The first user's tables have eight
  such columns (`class` in five
  `cadr` relations, `hash` in three `layout` relations).
* A row's values are checked to be Datalog values when it is built: an
  `Integer` in range, a `Symbol` the language can spell, a UTF-8
  `String`. `nil`, a `Float`, a missing column or an unknown one raises
  `Strata::ValueError`. A string is copied to a frozen plain `String`
  first and the copy is judged and kept, so a `String` subclass's own
  methods decide nothing and a caller changing its string later changes
  no row (R56). Whether a value fits its column's declared type
  is a finding instead (section 5.5), so a test can build a bad row on
  purpose.

### 5.3 Reading

```ruby
model.rows(:register)                       # Enumerator of rows, in the relation's order
model.rows(:register, device: :iob)         # rows whose columns equal these values
model.fetch(:register, id: :reg_tv_mode)    # exactly one row, else Strata::RowError
model.find(:register, id: :reg_nope)        # one row, or nil when absent
```

`rows` returns an `Enumerator`, so `map`, `group_by`, `to_h` and `lazy`
apply, and the rows come in the relation's order, so nothing a loader
builds depends on evaluation order. A `Database` answers the same methods
for the relations it states, without evaluating anything; that is how a
test finds the row it edits. It states every relation no rule derives,
and reads each row it states once however often it states it; reading
from it a relation a rule derives raises `RowError`, since only a model
knows those rows.

The keywords are a pattern: a row matches when each named column equals
its value. A relation or column the program does not declare raises
`ProgramError`, a value that is not a Strata value (R56) raises
`ValueError`, so a `nil` from a caller's own lookup cannot quietly match
nothing, and a value of another base type than its column's raises
`ProgramError`, on a model and a database alike, as a query keyword of
the wrong type does (R58). Only the base type is checked: on a model a
value outside its column's interval or domain matches no row, while a
database's stated rows may include a misfit row (R20) of the same base
type, which such a value finds.
`fetch` and `find` both want at most one row: `find` returns `nil` for
none, and both raise `RowError` for several, whose message gives their
number and the pattern.

A read with a pattern does not scan the relation. The first read of a
relation by a set of columns groups its ordered rows by their values in
those columns, and that index is kept with the model or database and
serves every later read by the same columns, in any keyword order; a
read without a pattern takes the ordered rows themselves. So a loader
fetching each of n rows by its key spends time in n, not n^2 (on the
development machine, Ruby 4.0.7, fetching each of 2,500 rows of seven
columns takes 0.04 s, against 0.85 s with a scan per fetch).

### 5.4 Queries

A query is a rule body, given as text, with values bound by keyword:

```ruby
model.query("register(id:, width: w), w > min, not register_io(register: id)", min: 8)
     .map { [_1.id, _1.w] }
```

A query takes no `name:` for its source, which is always `(query)`: a
keyword binds the variable of its name, and a query variable may be called
`name`, so such an option would capture it.

It returns an `Enumerator` of `Data` whose members are the query's
variables outside aggregate braces that no keyword binds, in order of
first appearance, one answer for each distinct combination of their
values, in R11's order. A keyword argument binds the variable of that
name to a Ruby value, so a value never enters a query as text and cannot
change what the query means. A query is parsed, typed and checked like a
constraint body, and planned and run as one: once, over the model's rows
of the relations it reads, with no findings, a failing binding giving no
answer. Two queries with the same members answer in the same `Data`
class, so their answers compare equal. Queries exist only in the
interface; files hold none.

A model keeps the limits of the check that made it, and each query
counts its steps from zero against them; crossing the step limit raises
`LimitError` located in the query's own source, `(query)` (R60). The
query takes no limits of its own: a loader that checks under small
limits queries under them too.

### 5.5 Findings

`db.check` returns every finding. A finding is one of a closed set of
`Data` classes, each including `Strata::Finding`:

| Class | Members | Means |
|---|---|---|
| `Violation` | `label`, `bindings`, `rows` | a `forbid` body holds: its variables' values, and the rows its atoms matched |
| `Misfit` | `row`, `column` | a value outside its column's type or interval |
| `Dangling` | `row`, `columns`, `target` | a row whose values in a reference's columns (a column typed by a domain, or the columns a parent clause names, in the clause's order) are not the first values of any row of the target, the domain or the parent |
| `Duplicate` | `relation`, `key`, `rows` | more than one row for a `lone` or `one` key |
| `Missing` | `relation`, `key` | no row for a value that `some` or `one` requires |
| `Restated` | `row`, `first` | a fact stated twice; `first` is where it was first stated |
| `Failure` | `operation`, `operands` | an expression failed while a rule or constraint ran (section 6.3) |

Every finding also has `location` (file, line and column of the fact, the
declaration or the `forbid`; of the rule, for a row a rule derives outside
its interval or domain) and `to_s`, one line `file:line:column: message`
in printable ASCII with every other byte written `\xHH`, so a hostile
string in a table cannot drive a terminal. A row added from Ruby carries
the file and line of the call that added it. `check!` raises
`Strata::Rejected`, whose `findings` are the same values and whose
message is one line giving their number and the first.

A report also carries `stats`, what its check counted: the stated rows,
and the rows and steps each node and constraint counted toward the
limits of R60, so a user can choose `limits:` and find the node or
constraint that costs the most. `report.stats` is a frozen `Strata::Stats`:

| Method | Is |
|---|---|
| `stated` | the rows the database states, each counted once: a statement R22 reports as `Restated` adds none |
| `nodes` | a `Stats::Node` for each node of the program, in the order every check of it evaluates them: each after the nodes it reads (section 6.1) |
| `constraints` | a `Stats::Constraint` for each constraint, in the order the check evaluates them, after every node |
| `rows`, `steps` | the totals, the sums over `nodes` and `constraints`: what the check counted toward `rows:` and `steps:` |

A `Stats::Node` has `relations`, the names of the node's relations;
`rows`, the rows its rules derived that count toward `rows:`; `steps`;
and `status`. A `Stats::Constraint` has `label`, `steps` and `status`,
since a constraint derives no rows. `status` is one of three symbols:
`:evaluated`; `:skipped` (R50), for one that counted nothing, so its
`rows` and `steps` are 0; or `:reused`, for one an edited database
gives again from an earlier check (section 6.2), with the rows and steps
it counted when it was evaluated, which the check charges to its budget
again. So the statistics of an edited database equal those of a fresh
database stating the same rows in the same order, but for `:reused`
where the fresh one has `:evaluated`. Counting changes nothing a check
gives, and the counts are not measures of time: a step is R60's unit,
one candidate row an atom examines. Like R60's counts, the rows and
steps may depend on the order of statements and literals, through the
order the planner joins atoms in; the findings, the skipped names and
the model do not.

The statistics belong to the report. A model does not carry them:
`db.check` returns the report of the same check whose model `check!`
returns. A check that crosses a limit raises `LimitError` and returns no
report, so it gives no statistics; the error names the rule or
constraint that crossed the limit (R60), and checking again under
larger limits gives the statistics of the whole check.

### 5.6 Editing, and how a negative test reads

```ruby
db.with(row, ...)        # a database that also states these rows
db.with(text: facts, name: "two_owners")  # ... the rows facts text states
db.without(row, ...)     # a database that does not state them
db.replace(old, new)     # without(old).with(new)
```

Each returns a new database and leaves `db` as it was. An edit that
changes nothing is refused with `Strata::RowError`: adding a row already
stated, removing one that is not. So a test whose edit no longer selects
a row fails at the edit, not by passing for the wrong reason. An edit
may add a row of any relation, as a facts source may state one, and
remove any row but one a rules source states (section 4, R57), so the
in-memory path obeys the same rule as the files.

An edit takes rows of its database's program, built by their relation's
row class; anything else, a row of another program's class included,
raises `ValueError`. A row class checks a row built by `new` or by
`with` (before Ruby 3.3 `Data#with` skips `initialize`, so the row
class's `with` builds through `new`), and the edit checks every value
again, so a database holds only values R56 passed whatever built the
row. A call's rows are taken in
order, and each must change something: `with(r, r)` and `without(r, r)`
are refused, and so is an edit given no row. A row an edit adds as a
Ruby object is located at the file and line of the call, column 0
(R51), and an edit by rows counts as one more source after every source
and every earlier edit, so its rows order after them (R22, R52).
`replace` is one edit: its new row is located at the `replace` call. An
edit from text, below, takes one source position for each text and
locates its rows at their facts.

`with(text:, name:)` reads the rows to add from facts text instead
(R64), by the function that reads a database's facts sources, so it
accepts blocks and raises what a facts source of the same text raises,
at the same location. Each row is located at its fact, `name:line:column`
with `(text)` when no name is given, and each text takes a source
position of its own after every source and every earlier edit, so a text
edit of a database no edit has made reports exactly as the database
built with the text as its last facts source. Its `RowError`s are
located at the fact at fault; a text that states no row is refused by
name. One call takes rows or text, not both, and `name:` only with
`text:` (`ValueError`); `without` and `replace` take rows only, since a
removed row has no finding to locate. `name:` labels locations and is
never opened, and `Database#sources` does not list an edit's texts.
The reasons are in
[design-join-and-named-edits.md](design-join-and-named-edits.md)
section 2.

The shared rules-test harness is one helper,

```ruby
def assert_findings(db, &expected)
  findings = db.check.findings
  assert expected.(findings), findings.join("\n")
end
```

and a negative case is an edit and a pattern over the complete list:

```ruby
DB = LM::Devices.database(PROFILE)    # parsed, typed and planned once per process

def test_a_citation_ending_before_it_starts_is_rejected
  cite = DB.fetch(:cite_file, fact: :reg_tv_sync_address, first: 282)
  assert_findings(DB.replace(cite, cite.with(first: 288, last: 282))) do
    _1 in [Strata::Violation[label: :range_order, bindings: { fact: :reg_tv_sync_address }]]
  end
end
```

The array pattern has one element, so a second finding of any kind fails
the case. A broken declaration reads the same way: removing `cites_by`'s
row for `:disk` must give `[Strata::Missing[relation: :cites_by, key: {
doc: :disk }]]`. No file is written and no process starts.

### 5.7 Programs and facts from Ruby values

The parser produces a tree of frozen `Data` nodes in `Strata::Syntax`
(`Declaration`, `Rule`, `Forbid`, `Atom`, `Comparison` and so on; a
location takes no part in a node's equality). The same nodes can be
built in Ruby and passed as `statements:`. A tree the parser builds
prints back to text that parses to an equal tree, and one built in Ruby
to text of the same meaning,
so a generator that emits rules builds nodes
and pastes no strings. There is no second, Ruby-only way to write a rule.

The statements enter the program as that text: printed one a line, they
are one more rules source, named `(statements)`, after the files and
the text, so the parser is the one way in and an error is located in
the printed text (R51). After the parse each statement is compared with
the one the text gave in its place, apart from what printing may change
without changing meaning: locations, written parentheses, an integer's
unwritten base (decimal), and a `-` on an integer constant, which the
parser reads as part of the constant in a fact, an atom or an interval
bound and as a negation in an expression. A statement that differs (a name holding text of its own,
a member of a kind the parser never builds) raises `ProgramError`; it is
never read as what its text happens to spell. A constant whose value is
not a Strata value (R56) raises `ValueError` as it prints, and anything
in `statements:` but a declaration, fact, block, rule or constraint
raises `ProgramError`. A member Ruby cannot print at all, such as a
body that is not a list, raises Ruby's own error, and so does an
expression nested deeper than the Ruby stack, since printing an
expression recurses (`TODO.md`); blocks print with an explicit stack
(docs/design-labels-blocks-and-text.md section 6.3).

`Strata.dump(rows)` writes rows as facts, one per line, columns named, in
the relation's order; parsing the text gives the rows back. An integer is
written in the base its column's interval is declared in (`address:
0o0..0o77777777` writes octal), so the declaration is the one place that
says an address reads in octal, and a finding quotes it the same way.

### 5.8 How a loader shrinks

A loader keeps only what builds its model: the declarations are its
schema and its column list, and the check is its validation. In the
first user (section 1):

```ruby
module LM
  module Devices
    RULES = %w[metadata.dl devices.dl].freeze
    FACTS = %w[documents.dl devices.dl].freeze

    module_function

    def program(dir)  = Strata.program(files: RULES.map { File.join(dir, "rules", _1) })
    def database(dir) = program(dir).database(files: FACTS.map { File.join(dir, _1) })
    def load(dir)     = build(database(dir).check!)
  end
end
```

A model type that only repeats a relation can be that relation's row,
and a facts writer builds rows with the row classes and writes them with
`Strata.dump`. lispm-unkernel's E1 measures what this removes from its
loaders.

### 5.9 Errors

All errors descend from `Strata::Error`. Nothing returns `nil` to mean
failure; `find` returns `nil` for "absent", and says so in its name.

| Error | Raised when | Carries |
|---|---|---|
| `SourceError` | a file cannot be read, is larger than the source limit, or is not UTF-8 | the path |
| `ParseError` | a source or a query is not in the grammar | location |
| `ProgramError` | a program, query or read is ill-formed: an unknown relation or column, a relation declared twice, a type clash (a query keyword or a pattern value of another base type than its variable or column included), an unsafe or once-used variable, a constant outside its column's interval or a closed domain's known values, recursion through `not` or an aggregate, a statement in `statements:` that is not a statement node or prints to text of another meaning (5.7) | location |
| `ValueError` | a Ruby value is not a Datalog value, a row lacks a column or names one its relation lacks, an edit is given anything but a row of its program, or `Strata.dump` anything but a row; a limit is not a positive `Integer`; a source `text:` is not a `String` or a list of `String`s, a query text not a `String`, or a `name:` not a `String` or a list of `String`s as long as the texts; `with` is given rows and `text:`, `name:` without `text:`, or another keyword (R64) | the value, or the column's name |
| `RowError` | `fetch` finds none or several rows, or `find` several; a database is read for a relation a rule derives; an edit changes nothing or removes a row a rules source states | the relation and pattern; for a fact of an edit from text, its location (R64) |
| `Rejected` | `check!` on a database with findings | the findings |
| `LimitError` | a check or a query crosses a limit (section 7.4) | the limit and where |

The first error in a program stops its construction: it is a mistake in
how the program is written. Findings are never errors until `check!`:
they are facts about the data, and all of them are listed. One sentence
separates the two: what no source could state raises; what a source can
state but the declarations and constraints refuse is a finding.

## 6. Checking

### 6.1 One graph

The program's relations and constraints form a dependency graph: a rule's
head reads the relations of its body, a reference (a column typed by a
domain, or a parent clause) reads its target, a constraint reads its body's relations. Relations that
depend on each other form one node. This one graph gives stratification
(a `not` or aggregate edge inside a node is the error of section 4), the
order of evaluation (a node runs when the nodes it reads are complete),
what to share after an edit (section 6.2) and what to skip after a
finding (section 6.3).

### 6.2 Sharing after an edit

A node's result is a function of the relations it reads. `db.with(row)`
makes a database whose statements differ from its receiver's only in the
relation of the row. When the new database is checked, a node none of
whose relations or inputs changed is not evaluated again: it is the earlier result. Parsing,
typing and planning belong to the program and are never repeated: when
a program is built it computes, once, each node's relations, rules,
what the node reads (its edges in the graph of section 6.1) and its
compiled plans, the exit plans and the semi-naive variants, and each
constraint's plan; a planning fault is an error of the build, and every
check of every database of the program runs those plans. A compiled
plan holds nothing of a check; the tables it reads, the budget it counts
toward (R60) and the aggregate results it keeps (R43) belong to the
check running it. Whole nodes are reused, with no bookkeeping per row:
a check still stores every stated row and copies a reused node's rows
into its own tables, a cost in proportion to the rows, but runs no rule
of a reused node. An edit to a relation most rules read (a citation, a
`fact` row) costs one evaluation without parsing, which section 7.3
estimates.

A database an edit made does not keep the database it was made from.
For each `limits:` value it keeps the check result it can reuse, that of
the nearest database in its line of edits that had completed a check
under those limits when it was edited, and the names of the
relations its edits changed since. A check result keeps, for each node
and constraint, the findings it gave, whether it was unclean, and the
rows and steps it counted toward the limits, and the rows of every
relation. A node none of whose relations was changed, and which reads
none of those relations, directly or through the nodes it reads, gives
its earlier findings, rows and uncleanness again; every other node is
evaluated, and its relations count as changed for what reads them. A
constraint reading no changed relation gives its earlier findings again.
So a loop of edits keeps no chain of intermediate databases alive, and
the findings, skips and model are those of a fresh check (section 6.3
and R50 decide which nodes run, exactly as there). This holds because
evaluating a node reads only its own relations, the relations it reads
and the budget, and changes only what a check result keeps of it.

A reused node or constraint counts toward the check's budget the rows
and steps it counted when it was evaluated. When those counts do not fit
what is left of the budget, it is evaluated again, so the limit is
crossed at the rule or constraint where a fresh check crosses it. A
check of an edited database therefore crosses a limit exactly when a
fresh database stating the same rows in the same order does, under the
same limits (R60).

### 6.3 Findings stop what reads them

A node whose relation has a finding (a misfit row, a broken key, a
restated fact, a failure) is unclean. Nothing that reads an unclean node
is evaluated: its rows would be computed from data that broke its
declared shape, and their findings would be noise. `Report#skipped` names
the relations and constraints not evaluated, so nothing is dropped
silently. Independent parts of the program are still checked, so one run
lists every finding that does not follow from another.

An expression that fails (section 4) ends its node with one `Failure`,
the first met; which of several failing bindings is met first is not
specified. `check` therefore never raises for anything the facts cause,
except a crossed limit.

## 7. The engine

### 7.1 Stages

```
sources -> lexer -> parser -> tree (frozen Data)
        -> resolve (names, columns, the column: shorthand, blocks)
        -> type and safety checks, constants against their columns
        -> dependency graph (nodes, stratification)
        -> plans (one per rule and constraint)               = Program
stated rows + Program                                        = Database
        -> evaluate node by node, check each relation's declaration
        -> constraints                                       = Report / Model
query text + keywords + Model
        -> parser -> checks -> plan -> run                   = answers
```

Everything down to `Program` depends only on the rules sources and runs
once. A query goes through the same parser, checks and planner each
time it is asked, then runs once over the model's rows. The lexer and parser are hand-written (recursive descent over
`StringScanner`); every token keeps its file, line and column.

A facts source, most of what a database reads, goes to the fact reader
(`lib/strata/fact_reader.rb`) first. It reads the plain form of facts
and blocks, which is all a valid facts source holds, straight to the
records the stated rows are checked from, with no tokens or tree
between, and gives up on anything else; the sources then go through the
lexer and parser, which raise the error the language asks for. Every
error so comes from the parser, and a property test checks that the
reader reads exactly what the parser reads.

### 7.2 Representation

* A value is a Ruby `Integer`, `Symbol` or frozen `String`. Their own
  `eql?` and `hash` keep the three types apart, so nothing is tagged.
* A stored row is a frozen `Array` of values in column order; a row
  `Data` is built from it when the interface hands one out. A relation
  is a `Hash` from row to `true` (set membership and insertion order in
  one structure) plus indexes, each a `Hash` from the values of a column
  set to the rows that have them. The plans say which column sets are
  looked up, so the program bounds the number of indexes; an index is
  built at its first lookup.
* A plan orders a body's positive atoms (most bound columns first, text
  order breaking ties), then places the other literals by the rule of
  section 4. The order depends on the program alone, never on a
  database's rows, so one plan serves every database (section 6.2). It
  becomes a chain of Ruby lambdas, one per literal, reading and writing
  numbered variable slots; the check running it hands it its tables in a
  slot. No Ruby source is generated and nothing is `eval`ed.
* Within a node, rules run semi-naively: after the first round a
  recursive rule joins only against the rows the previous round added.
  A node without recursion runs each rule once. A relation's rows are
  append-only during a check, so what a round added is a range of row
  positions, and a rule with k atoms over its own node runs as k
  variants (variant i reads atom i's new rows, the older rows of the
  atoms before it and all rows of those after it), so each derivation is
  made exactly once; a round's rows are inserted after it. A variant
  whose views are empty in a round is not run. This is the fixed point
  of relic's evaluation design
  (`~/relic`, `specs/design-eval.md`).

### 7.3 Expected performance (provisional)

A probe on the development machine (Ruby 4.0.7, no JIT) takes about
2 microseconds to store a row with one index entry and probe it, and
0.7 microseconds to build a row `Data`. By the work of section 1
(`cadr`: 3,380 derived rows and 68,329 steps) the largest table should
evaluate in 0.1 s to 0.2 s and its 3,100 lines parse in a similar time.

| | awklog arrangement | Strata, expected |
|---|---|---|
| load of `devices` | 0.73 s | under 0.3 s, Ruby start-up included |
| load of `cadr` | 2.0 s to 2.2 s | under 0.5 s |
| one negative case | one process, about 1 s of CPU | one evaluation without parsing, under 0.1 s |
| the device table's 61 cases | 58 s of CPU | under 6 s in one process |

The first user's experiment E1 measures these (section 1); if its loads
are slower than awklog's, it keeps awklog. Nothing in the design depends on a cache on disk.

### 7.4 Limits and the threat model

Strata does not defend against hostile programs or hostile data
(section 2). Its guards catch mistakes and keep Ruby itself working:

* **No evaluation of table text.** Sources are read as bytes, at most one
  past the size limit,
  checked to be UTF-8 without NUL, and parsed by the engine's own parser.
  There is no include directive, so a source cannot name a file, and
  no function takes a pattern.
* **Structural limits.** A source is at most 16 MB, an expression nests
  at most 32 levels, blocks nest at most 32 deep, a body holds at most
  256 literals and a declaration at most 256 columns, so neither the
  parser, a join nor a row class can exhaust the Ruby stack. Nothing
  recurses in Ruby in proportion to the data: a node's fixed point is a
  loop over rounds, and blocks are read, printed and expanded by loops
  over explicit stacks, the printer indenting no deeper than the block
  limit, so a tree built in Ruby of any depth prints to text linear in
  its size (docs/design-labels-blocks-and-text.md section 6.3).
* **Runaway guards.** `db.check(limits:)` takes a `Strata::Limits`
  (`rows:`, `steps:`): how many rows the rules may derive and how many
  candidate rows the atoms may examine. The defaults are 2,097,152 rows
  and 100,000,000 steps (**provisional**; the largest table derives
  3,380 rows in 68,329 steps). A rule that makes a new value every round
  crosses the rows limit; a join that keeps nothing crosses the step
  limit. Either raises `LimitError` at the rule or constraint that was
  running, naming it; a query counts its own steps under its model's
  limits and raises at the query (section 5.4). The guards are not accounting: stated rows,
  findings, indexes, aggregate memos and string sizes cost nothing, and
  whether a guard trips, and which rule it names, may depend on the
  order of statements and literals (deterministically, run to run). The
  model and the findings never depend on that order.
* **Bounded values.** Every arithmetic result is checked against the
  integer range, and a computed string is at most 65,536 bytes.
* **Safe reports.** `to_s` of findings and errors is printable ASCII
  (section 5.5).

A caller that checks input it does not trust runs the check under
operating-system limits on memory and time.

## 8. Concurrency and failure

Programs, databases, reports, models, rows and findings are immutable
after construction (what they keep, below, never changes what they
answer) and may be read from any number of threads. The rules
tests run their cases in parallel against one shared base database, each
deriving its own edited value. A database keeps the result of its check,
so a second `check` or `check!` returns the same report or model, or
raises `Rejected` with the same findings, without evaluating again. It
keeps one result for each `limits:` value it completes a check under: a
check under other limits evaluates again, and a check that crosses a
limit keeps nothing, so a check's outcome is always that
of a fresh database with the same rows under the same limits (R60),
whether or not it reuses an earlier check's results (section 6.2). A
program compiles its plans when it is built and never changes them.
Two threads that ask together may both compute a result; the first one
kept is the one every later caller gets, and either is equivalent to the
other. A
database keeps every result it completes for its lifetime, so a caller
that checks one database under many limits values keeps that many. A
result keeps the rows of every relation, whether or not the check had
findings, for the databases edits of it make (section 6.2); an edited
database also keeps, for its lifetime, the earlier result it reuses, so
a checked edited database holds the rows of two checks. A model
puts a relation's rows in order when they are first read, and keeps
them. Nothing is promised about Ractors.

An error raised while a program is built or a database is checked leaves
no partial object; a `LimitError` from a runaway guard is such an error.
The engine does not bound the memory or time a program or its data take
beyond those guards (section 7.4), so a check of untrusted input runs
under operating-system limits, and running out of memory fails as Ruby
does. The engine writes no files, starts no processes and reads no
environment variables.

## 9. Tests

The specification is the language reference and this document. Agreement
between the engine's own evaluators shows consistency, not correctness,
so the spec suite's expected results are written by hand from the
reference. Each test is paired with a seeded failure that shows the test
can fail.

| Test | Passing case | Seeded failure |
|---|---|---|
| spec suite | for each rule of the reference, small programs with their expected rows, findings or error, written by hand | a case with a deliberately wrong expectation must be reported as failed; a reference rule with no case fails the suite |
| naive against semi-naive | random safe, stratified programs give the same model under the semi-naive evaluator and a naive one that reruns every rule until nothing changes | a test-only evaluator that drops one delta join must be caught |
| indexes | the same programs give the same model with index lookups replaced by scans | a test-only index that omits one row must be caught |
| order independence | shuffling statements and body literals changes neither the model nor the findings | an unguarded division by a zero in the facts must be a `Failure` in every order |
| join | for generated lists of strings and of symbols, with repeats, and a generated separator, stated in two orders, `join` equals a reference that sorts the texts by their code points, or its `Failure` with the reference's byte count past 65,536 (R65) | a fold that joins in the order solutions arrive must be caught |
| replace and capital | for generated texts over a small alphabet, `replace(s, t, u)` and `capital(s, sep)` equal a reference that scans occurrences with `String#index` and joins the pieces, or the `Failure` past 65,536 bytes, and so does `replace(capital(s, sep), sep, u)` for a non-empty sep with no upper-case letter (R37, R39) | a `replace` reading u as a `gsub` template, a `replace` through `split`, and a `capital` through `upcase` must each be caught |
| edit equals rebuild | for random edits, of any relation (R23, R57), `db.with(r).check` equals the check of a database built from scratch with the same rows, statistics included but for their `:reused` marks, under the default limits and under small ones, a crossed limit's message and location included | a test-only edit that removes only a row's first statement, a test-only graph that hides one dependency edge, one that hides the domains typing a node's columns, a reused node whose statistics lose its steps, a reused node that does not charge its recorded steps, and a reused node reading a relation the rules state or derive must each be caught |
| round trip | `parse(print(tree)) == tree`; `parse(dump(rows)) == rows` | a printer that drops a column must be caught |
| typing | a program that passes the type check never fails on a value's type | a seeded ill-typed comparison must be refused when the program is built |
| limits and malformed input | mutated sources raise only `Strata::Error`, and every run ends within its limits | a runaway rule and a cross product must each raise `LimitError` naming the rule |
| generated row classes | a generated member is called | a column named `hash` must be refused |
| the first user's tables | each table loads, and its loader's model equals the model the awklog arrangement builds; this test belongs to lispm-unkernel's E1 (section 1) | every existing negative case, restated as an edit, draws exactly its finding |

The tests are Minitest, run by `rake test`, and never reach the
network. The random programs come from a generator that prints its seed.

## 10. Packaging and licence

* **Layout.** A gem named `strata-datalog`, since `strata` on
  rubygems.org is an unrelated gem; the library is still loaded by
  `require "strata"` and is the module `Strata`. `lib/strata.rb` and
  `lib/strata/`; the language reference at `LANGUAGE.md`; tests under
  `test/`, the spec cases in `test/spec/`. A small command, `strata`,
  checks files and answers a query from the shell, as `awklog -q` does
  (section 10.1).
* **Independence.** `lib/` uses the Ruby standard library only; a test
  checks that loading it pulls in nothing else.
* **Licence.** Project-owned, MIT, with the SPDX header and copyright
  line of CLAUDE.md. It is written from this design and its own
  reference; no awklog source is copied into it.

### 10.1 The `strata` command

```
strata [options] RULES.dl... [--facts FACTS.dl]...
  -f, --facts FILE         a facts source (repeatable)
  -q, --query TEXT         answer a query on the model (repeatable)
  -b, --bind NAME=VALUE    bind a variable of the query before it (repeatable)
      --format FORMAT      write answers as text (the default) or tsv
  -d, --dump RELATION      write a relation's rows as facts (repeatable)
  -E, --dump-all           write every relation's rows as facts
      --rows N             the most rows the rules may derive
      --steps N            the most steps the check may take
  -v, --verbose            print check statistics to stderr; -vv in detail
  -h, --help               print this text and exit
  -V, --version            print the version and exit
```

The command is `exe/strata`, which only calls `Strata::CLI.run(argv,
stdout:, stderr:)` (`lib/strata/cli.rb`); `run` returns the exit status,
so the tests call it in the process; `exe/strata` is the boundary of
the run (Errors below). It is not loaded by `require "strata"`.

* **Sources.** The operands are rules sources, built into one program in
  the order given (`Strata.program(files:)`); each `--facts` file is a
  facts source of the database, in the order given (R2, R23). A rules
  source cannot be passed as facts by mistake: a facts source holding a
  declaration or a rule raises `ParseError` (R2).
* **Arguments.** The options are the eleven listed, each spelled whole:
  no abbreviation, and no grouping of short options but `-vv`, which is
  `-v` given twice. One marked repeatable may be given more than once,
  and `-v` once or twice; another option given again is a usage
  mistake, so no value given is overridden unseen. `--help` and
  `--version` are answered once the whole line is read, so an unknown,
  repeated or malformed option elsewhere on it is still reported; the
  rules for a run's whole line (a rules source given, options that do
  not mix) are not applied, since no run follows. A long option takes its
  value after `=` or as the next argument, a short one as the next
  argument, whatever that argument is. `--rows` and `--steps` take
  decimal digits only, `--format` exactly `text` or `tsv`. Options and
  operands may come in any order; `-`, and any argument not starting
  with `-`, is a rules source, and so is every argument after `--`, so
  a file whose name starts with `-` can be named. The arguments are
  parsed by the command itself from this list, not by a library, so
  they mean the same on every Ruby. Each is read as bytes: a query or
  binding value that is not UTF-8 is refused by R1's source checks, and
  a file name is used as given. The command reads the
  files it is named and nothing else: no standard input, configuration
  file or environment variable.
* **Checking.** The database is checked under the limits given, by
  default those of R60. Every finding is printed to standard output by
  its `to_s` (R53), one a line, in R52's order, and the exit status
  is 1; no query is answered and nothing is dumped. Without findings,
  queries or a dump nothing is printed and the status is 0.
* **Statistics.** With `-v` the command writes the totals of the
  report's `stats` (section 5.5) to standard error on one line, once
  the check completes and before anything else is written; with `-vv`
  it writes after them one line for each node and then each constraint,
  in the order of `stats`, so a label several constraints carry has a
  line for each. Standard output is unchanged, so it stays
  for findings, answers and dumps. The lines are for people, and their
  form is fixed:

  ```
  strata: 4 stated rows, 7 derived rows, 13 steps
  strata: node e: 0 derived rows, 0 steps
  strata: node p: 3 derived rows, 3 steps
  strata: node q: 3 derived rows, 6 steps
  strata: node s: 0 derived rows, 0 steps
  strata: node t: 1 derived row, 1 step
  strata: constraint big: 3 steps
  ```

  A count of one takes the singular. A node is named by its relations,
  separated by `, `. The line of a node or constraint that was skipped
  (R50) ends `, skipped`. The statistics are written whether or not the
  check has findings; a check that raises, with `LimitError` or any other
  error, writes none, and its error is the only line on standard error.
  An error after the check, from a query or a dump, follows the
  statistics there.
* **Queries.** Each `--query TEXT` is answered on the model (R58), under
  the same limits (R60), in the order given. Each `--bind NAME=VALUE`
  gives the `--query` before it the keyword `NAME`; `VALUE` is one
  constant as a fact writes it (R6 to R8: `16`, `-1`, `0x1f`, `:iob`,
  `"text"`, shell quoting aside), read by the parser as a source of its
  own named `(bind NAME)`. Neither a query nor a value is ever evaluated
  as Ruby: text that is not one constant, such as `system("ls")`, raises
  `ParseError` there. Each query's answers are a block of lines, in R58's
  order, written in the `--format` given, and one empty line separates
  two blocks. Every query is answered before anything is written, so a
  query that raises leaves standard output empty. The status is 0
  whether or not there are answers.
  * `text` writes each answer as its members written as a fact's columns
    are, `(id: :tv, w: 16)`: a symbol `:name`, a string quoted as R61
    writes it, an integer in decimal, since an answer member has no
    column to take a base from. The line is made printable as R53 makes a
    report. A query without answer members writes `()` once when it
    holds and nothing when it does not. No line of a `text` answer block
    is empty, so the blocks are told apart by the empty lines between them.
  * `tsv` writes a header line of the answer members' names, then each
    answer on a line, its values in member order separated by one tab:
    an integer in decimal, a symbol as its name without the colon, a
    string as its characters, in UTF-8. In a symbol or string a
    backslash is written `\\`, a tab `\t`, a line feed `\n` and a carriage
    return `\r`, so no value holds a tab or ends a line, and a reader
    undoes the four escapes to get the value back. Nothing else is
    escaped: TSV is data for a program, and R8 keeps every other control
    character below U+0020 out of a string. A query without answer
    members writes an empty header line and one empty line when it
    holds; such a query, or one whose single member is an empty string,
    writes empty lines that the separator between blocks does not tell
    apart, so a reader of several such queries runs each on its own.
    Since TSV and a dump are written for a program or a file, not a
    terminal, they keep the C1 and other format characters R8 admits
    (U+0080 to U+009F, bidirectional controls) as they are.
* **Dumps.** `--dump RELATION` writes the model's rows of the relations
  named, and `--dump-all` of every relation, by `Strata.dump` (R61):
  facts in R61's order, strings written as themselves so that the text
  parses back, not made printable. A relation the program does not
  declare raises `ProgramError`. Given back with `--facts` to the same
  rules, a dump is a database stating its rows (R23): a dumped row a
  rules source states is restated (R22), and one a rule derives is
  stated as well as derived, so the dump of relations that no rule
  derives and no rules source states gives back the same rows. A dump is
  not given together with a query, nor `--dump` with `--dump-all`: each
  run writes one kind of output, and no option is ignored.
* **Errors.** A `Strata::Error` (section 5.9) while building, checking,
  querying or dumping prints its message, one located line (R53), to
  standard error, and the status is 2. So does a usage mistake, prefixed
  `strata: ` and followed by the usage line: an unknown option or
  format, a missing or malformed argument, an argument given to an
  option that takes none, an option given twice that is not
  repeatable, `-v` given more than twice, no rules source, `--bind` before any
  `--query` or without a name and `=`, one name bound twice for a
  query, `--format` without `--query`, a dump together with a query, or
  `--dump` with `--dump-all`. `exe/strata` is the boundary of the run:
  it flushes standard output within it, and any other exception, a bug
  or a broken output stream, prints `strata: ` and its class and
  message, and the status is 2, never the 1 that means findings.

## 11. Decisions

The owner settled these; each states its reason so a later change can
weigh it.

1. **The name is Strata**, and the file suffix stays `.dl`, though no
   other Datalog engine reads the files.
2. **Integers have magnitude below 2^64.** That holds every 64-bit word,
   signed or unsigned, so a mask needs no splitting. awklog's 2^53 - 1
   gains nothing in Ruby, and unbounded integers would need one more
   limit to explain.
3. **Statements read `head if body.` and `forbid label if body.`** The
   form is Ruby's modifier `if`, which a reader of the Ruby-literal
   values already parses, and `:-` would lex as the Ruby symbol `:-` in a
   language whose symbols are written `:name`.
4. **A violation keeps its rows.** `Violation#rows` holds the rows a
   `forbid`'s atoms matched, for the least match in row order, so a test
   can assert a violation is about the row it edited and each row gives
   its source line, at one array per violation.
5. **E1's gates are the first user's (section 1):** models equal, headers
   byte-identical, a column named once, no process per case, not slower;
   the engine's size is reported beside them.
6. **A fact stated twice is always a finding**, not an opt-in per
   relation; no table needs to restate a row.
7. **There is no `db[:relation]`.** `program[:relation]` is the schema and
   its row class; rows are read by `rows`, `fetch` and `find`, so `[]`
   keeps one meaning.
8. **A database is built from sources only.** `program.database` takes
   `files:` and `text:`; rows built in Ruby are stated by an edit,
   `program.database(...).with(*rows)`, located at the call (R51).
9. **Prose goes in a raw text block** (R8), for a work tracker whose
   items each carry a paragraph of markdown with quotes, backticks and
   backslashes. The closing `"""` sets the indentation removed, as in
   Swift, so the indentation a fact adds goes (four spaces would make
markdown a code block), and because one line says it where Java's
least-indented-line rule
   makes every line a candidate; indentation compares character by
   character, so a tab and spaces never pass for each other without a
   tab-width rule. The block has no escapes at all, so a body cannot hold
   `"""`: prose that needs one joins a quoted literal (`"\"\"\""`).
   Prose that must hold no line feed, such as a Markdown table cell, is
   a folded block, opened with `""">`: the same body, read and checked
   the same way, each line then trimmed and the lines joined by single
   spaces; an empty line, a paragraph break the value cannot hold, is
   refused (docs/design-labels-blocks-and-text.md section 3). Left out
   because no user needs them: escapes and line continuation inside a
   block, a delimiter of more quotes, trimming trailing spaces of a raw
   block, and writing blocks when dumping, since a dump is read by
   programs.

## 12. Risks

| Risk | Likelihood | What keeps it small |
|---|---|---|
| A bespoke language to maintain: its reference, parser and semantics are this project's alone | certain | The language stays small: no positional arguments, no undeclared relations, no warnings or strictness flags, no queries in files, no ordering across types, five aggregates, a fixed catalogue of functions. A feature enters only when a user needs it, with its reference text and spec cases. The tree prints back to text, so the files can be rewritten mechanically if the language is ever replaced. |
| An engine bug accepts a bad table or returns wrong rows | medium at first | Hand-written spec expectations; the properties of section 9; model equality with an independent engine at each of the first user's table switches, and that user's standing guards (its profile-datalog.md section 7). |
| The engine is slower than estimated | low | E1 measures before anything is adopted; the work per table is small and measured. |
| The first user's rewrite of its 2,500 lines of rules changes what a check means (section 1) | medium | In the change that ports a table, every constraint's negative case must draw exactly its finding and the loader's model must be equal. |
| A mistaken rule runs away: a cross product, or a recursion that keeps growing | medium | The rows and steps guards stop it with a `LimitError` naming the rule (section 7.4). |
| A hostile table exhausts memory or time in the build process | low: tables are their users' own reviewed files | Out of scope (section 2): untrusted input runs under operating-system limits. The structural limits keep Ruby itself safe and no table text is evaluated. |
| A later Ruby adds a public method that a column is named after | low | The refusal is at the declaration and loud; the fix is a renamed column. |
