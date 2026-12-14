# Shared labels, folded text, two text functions, parent columns and nested blocks

This document designs five changes to Strata that a second user's
converted tables ask for: several constraints under one label, a text
block that folds its lines into one, the text functions `replace` and
`capital`, parent clauses over any columns of a declaration, and blocks
that take their parent's key and nest. It also records three requests
left out and why. It extends [the design](design.md) and follows
[design-join-and-named-edits.md](design-join-and-named-edits.md).
[LANGUAGE.md](../LANGUAGE.md) holds the rules and wins where the two
disagree. No rule number is new; every number cited is a rule of the
reference that changes or that the change relies on.

## 1. The changes and the idea behind each

| Idea | Completes | Rules |
|---|---|---|
| A label is a name that findings carry; each `forbid` statement is its own constraint, so a label's violations are those of every constraint carrying it, each at its own `forbid`, as a relation's rows are the union over its rules | the constraint, whose label is a name and not an identity | R47, R50 |
| A folded block is a function of what a text block already reads: its body lines, trimmed and joined by spaces | the raw text block, which joins its lines by line feeds | R8 |
| The occurrences of a text in a string, found once, serve two functions: one replaces them, one capitalises the pieces between them | the text functions, which find (`index`) but cannot rewrite | R37, R38, R39 |
| A reference is already any list of a relation's columns; a parent clause is a reference, so it may name any columns | the parent clause, which must name the first columns | R13, R15, R17, R63 |
| A block abbreviates what its facts share, and a parent clause already says which columns a child shares with its parent | the block, which shares one column and does not nest | R21, R59, R64 |

**A block abbreviates and never adds information.** A block stands for
its *expanded fact statements*: the head's fact, then each inner fact
with the columns it takes written out, in text order, a nested block's
in its place. A source means what its expanded statements mean, and
R22 counts them. Two sources whose expanded statements are the same,
each stated the same number of times, have the same rows and the same
findings, up to what R46 lets text order fix (locations, which
statement a `Restated` is reported at and its `first`, and the others
R46 lists). The equivalence is between sources that are both
accepted: 33 heads nested in one another fail R59's depth limit, while
the same statements written flat are accepted (section 6.4). So blocks
may be split, merged, nested and flattened freely, within that limit,
as long as no expanded statement is added or lost. Splitting a block
into two under the same head is not such a rewrite: the second head
states its row again, R22 reports a `Restated` there, and the head's
node is unclean (R50). A relation that depends on it from another
node, as the inner relation of a block usually does, is skipped: its
rules do not run and its rows are not checked, though its inner facts
are still statements and a `Restated` among them is still reported. A
relation in the head relation's own node, as section 6.3's `part` is when a rule
`item(name: x) if part(item: x).` puts `item` and `part` in one node,
is checked in full beside it. Merging the two blocks removes the
repeated statement and its finding. Section 6 widens what a block may
abbreviate and keeps this line; section 7.1 declines a request that
would make a block's text order a value, and crosses it.

Left out, each for want of a need that pays for it:

* **A column filled from block order** (section 7.1).
* **A statements-only mark on a declaration** (section 7.2).
* **A row-producing `split`, `camel` and `pascal`, `rank`, and
  `join(w by k, sep)`** (section 7.3).
* **A name for each branch of a shared label.** The location of each
  `Violation` tells branches apart (section 2.3); a user who wants a
  stable name writes distinct labels.
* **A dump that writes blocks.** `Strata.dump` stays flat (R61); flat
  text parses back, and nothing reads a dump for its nesting.
* **Several parents for one relation.** A parent clause may name any
  columns (section 5), but a relation keeps at most one, so the nesting
  stays a forest.

## 2. Several constraints under one label

### 2.1 The need

A requirement that can break in several ways is several bodies. With
one constraint per label it is written as a helper relation with one
rule for each way and one `forbid` over it, or as several labels joined
by a naming convention that every consumer must know. The helper costs
a declaration with typed columns, and its `Violation#rows` show the
helper's row instead of the rows that broke the requirement.

### 2.2 What the code does

A label is checked once, when the program is built:
`Program.refuse_relation_labels` (`lib/strata/program.rb`) raises
`ProgramError` for a label that names a relation. Nothing keys anything
by label. The evaluator (`lib/strata/evaluator.rb`) appends a skipped
constraint's label to `@skipped` and lists each name once, sorted, in
the report (`Evaluator#call`); it makes one `Stats::Constraint` per
constraint, in statement order, and reports each `Violation` at its own
`forbid` keyword. Earlier outcomes are reused by a constraint's
position, not its label. A step limit names the label and is located at
the statement (`lib/strata/store.rb`). The command line prints one
stats line per constraint (`lib/strata/cli.rb`).

### 2.3 The construction

No check keeps labels distinct, and nothing else is needed. Each
`forbid` statement is one constraint: evaluated, skipped, counted and
reported on its own.

```
forbid task_owned if task(id:, owner:), not person(name: owner).
forbid task_owned if task(id:, team:), not team(name: team).
```

What tells the constraints under one label apart is their location,
and only that:

* Each `Violation` is located at the `forbid` keyword of the statement
  that fired (R51). A `Location` holds the source's position in
  statement order besides its file, line and column
  (`lib/strata/errors.rb:13-16`), so two findings whose printed
  locations are equal still differ. `forbid f if 1 = 1.` in two
  unnamed rules texts gives two findings that both print
  `(text):1:1`, with label `:f`, no bindings and no rows; their
  `location.source` differs.
* R52 sorts findings by location, so a label's findings come in the
  statement order of their constraints.
* `bindings` do not tell branches apart: two bodies may bind the same
  variables to the same values, or none, as above.
* `Stats::Constraint` carries a label and no location; the entries of a
  label are told apart by their order, which is statement order.

A check of distinct labels would protect against a copied `forbid`
whose label was not renamed. That mistake is silent at build time; each
constraint is still checked on its own, a violation it finds is located
at its own `forbid`, and the same mistake is silent for two rules with
one head.

### 2.4 The rules

* **R47.** Any number of constraints may carry one label, in one rules
  source or several; each is a constraint of its own. A label that is
  also a relation's name raises `ProgramError` (decision 13 stands).
* **R50.** `Report#skipped` lists each name once: a label is listed
  when at least one constraint carrying it is skipped. Whether all or
  some of a label's constraints were skipped is read from `Stats`, which
  has one entry per statement.
* **R48, R51, R52, R60.** Unchanged; each already speaks of one
  statement.
* **Interface.** `Program#constraints` may give one label more than
  once, in statement order; `Stats#constraints` has one
  `Stats::Constraint` per statement, in statement order. `strata -vv`
  keeps one stats line per constraint, so a shared label's line
  repeats, in statement order; the findings carry the locations.

### 2.5 Tests

Spec cases, each expectation written from R47, R50, R51 and R52:

* two constraints under one label, both firing: two `Violation`
  findings with that label, in the order of their `forbid` keywords,
  each with its own body's `bindings` and `rows`;
* the same with only the second body holding: one finding, at the
  second keyword;
* `forbid f if 1 = 1.` in each of two unnamed rules texts: two
  findings, both with label `:f`, empty `bindings` and `rows`, and the
  printed location `(text):1:1`, the first with `location.source` of the
  first text and the second of the second, in that order;
* one of the two reading a relation with a `Misfit`: `skipped` is
  exactly `[label]`, the other still reports its violation, and
  `Stats#constraints` gives the statuses `:skipped` and `:evaluated`, in
  statement order;
* both reading that relation: `skipped` holds the label once, and both
  stats entries are `:skipped`;
* a label that names a relation: `ProgramError`;
* no case expects two constraints with one label to be a program
  error.

Unit tests: `Program#constraints` giving one label twice, in statement
order; one label across two rules sources; the message of the
relation-name refusal naming the relation; `strata -vv` printing two
stats lines for the label, in statement order
(`test/test_strata_cli.rb`).

Seeded failures: a check that labels are distinct fails the first case
with a `ProgramError`; appending to `skipped` without listing a name
once fails the fifth with the label twice; findings keyed by label
and printed location, so that one replaces the other, fail the third
with one finding.

## 3. A folded text block

### 3.1 The need

Prose that must hold no line feed, such as a Markdown table cell, is
written as adjacent quoted literals, each needing `\"` for a quote and
a trailing space typed by hand. The raw text block (R8, design.md
section 11, decision 9) removes that cost, short of one thing: it joins
its lines with line feeds.

### 3.2 What the code does

`Lexer#string` (`lib/strata/lexer.rb`) reads a text block with
`text_block`: only spaces and tabs may follow the opening `"""` on its
line, the body lines are read up to the closing line with one carriage
return before each line feed removed (`body_line`), each is checked and
loses the closing line's indentation (`unindent`), and a raw block's
lines are joined by `"\n"` (`raw`), a folded block's trimmed and joined
by spaces (`fold`). `FactReader` is a `Lexer`
(`lib/strata/fact_reader.rb:40`) and reads strings with the same
method, so a facts source, a rules source and an edit from text read
text blocks by one piece of code.

### 3.3 The construction

The folded value is a function of the body lines a text block already
reads. Every rule about the body (indentation, control characters, no
`"""` inside, the closing line) applies unchanged, because the body is
read and checked exactly as a raw block's is; only what is made of the
checked lines differs: each is trimmed, one left empty is refused, and
they are joined by spaces. Checking comes before trimming: each line is checked against
the closing line's indentation, character by character, as it stands,
and only a line that passes is trimmed. So a line indented with spaces
where the closing line has a tab fails at its first differing
character, although trimming would have removed both.

The marker is `>` touching the opening quotes: `""">`. R8 makes text
after an opening `"""` on its line a `ParseError`, so no program that
parses changes meaning, a literal still begins with `"`, and "a `"""`
that starts a literal always opens a text block" stands.

```
note(item: :manual, part: :setup, text: """>
    Copy the "old" file first,
      then run the tool with \ as its separator.
    """).
```

The value is `Copy the "old" file first, then run the tool with \ as
its separator.`

### 3.4 The rules

**R8** gains a paragraph after the one defining a text block:

> A text block opened with `""">` instead of `"""` is *folded*. Its
> body is read and checked as a text block's is; its value is the body
> lines, each without the indentation and then without its leading and
> trailing whitespace (R3), joined by single spaces. Only spaces and
> tabs may follow `""">` on its line. A body line that is empty once
> trimmed raises `ParseError` located at its line, column 1. A folded
> block with no body line is `""`.

Consequences, none needing a rule of its own:

* The value holds no line feed and begins and ends with no whitespace.
  Runs of spaces inside a line are kept, and so are a tab and a
  carriage return inside a line.
* A source with CRLF line ends folds as one with LF: R8 removes the
  carriage return before each line feed, and a further carriage return
  at a line's end is R3 whitespace, trimmed.
* `\`, `"` and `#` stand for themselves, as in every text block.
* Adjacent literals still join with no separator (R8), and the string
  size limit applies to the joined value, after folding, so a short
  literal after a long folded block can take the whole over the limit.
* A folded block is a string literal wherever R8's grammar allows one,
  the separator of `join` (R65) included.
* `Strata.dump` writes every string quoted (R61), so the round trip
  holds without folded output.

**A blank line is refused.** A blank line in prose marks a paragraph
break, which a folded value cannot hold. Refusing it is the precise
error for a construct with no meaning here and leaves the meaning
free; prose with paragraphs uses the raw block.

**Decisions made here** gains: a folded block is a raw block whose
lines are trimmed and joined by spaces; it is marked `""">` because
that position is a `ParseError` under R8, while `>"""` would make a new
token that changes how `s >"""` reads in a body (R9).

### 3.5 Tests

Spec cases, each expectation written from R3, R8 and R64:

* three lines folded into one, a quote, a backslash and a `#` standing
  for themselves;
* a line indented further than the closing line, and one with trailing
  spaces and tabs, trimmed; a run of spaces inside a line kept;
* a source with CRLF line ends and tab indentation, one line holding a
  tab and a carriage return between two words, and one ending in a
  second carriage return before its CRLF: the inner tab and carriage
  return kept, the trailing one trimmed;
* a folded block with no body, `""`;
* a blank line, and a line of spaces only, each a `ParseError` at that
  line, column 1;
* text after `""">`, a `ParseError` at its first character; `""" >`,
  the same at the `>`;
* a line indented less than the closing line, the existing
  `ParseError` at the first difference; a line indented with four
  spaces under a closing line indented with one tab, a `ParseError` at
  column 1;
* a folded block joined with a quoted literal and with a raw block;
* a folded block in a facts source and in an edit from text (R64); a
  blank line in a folded block of an edit from text named `notes`, a
  `ParseError` located at `notes:` its line, column 1;
* a folded value of exactly 65,536 bytes accepted, whose raw body is
  longer, and one of 65,537 bytes a `LimitError`; a folded value of
  65,530 bytes followed by the quoted literal `"1234567"`, a
  `LimitError`;
* a `join` whose separator is a folded block of two lines, `"; or"`
  folded from `;` and `or`, joining two values;
* `Strata.dump` of a folded value, read back to the same row.

The fact reader's agreement test (`test/test_strata_fact_reader.rb`)
gains folded blocks among its values, CRLF line ends among its
layouts, and a blank-lined one among its malformed values.

Seeded failures: a fold that trims only trailing whitespace fails the
case with a further-indented line; a fold that trims before checking
the indentation accepts the four-spaces-under-a-tab case and fails it;
a fold that checks the size of each block rather than of the joined
value fails the adjacent-literal case.

## 4. `replace` and `capital`

### 4.1 The need

The second user writes each identifier in several spellings, all
derived from one snake_case name: Pascal case, camel case, a
capitalised form and plain lower case. With R37 alone, splitting at
`_` needs a recursive helper relation over character or word
positions, whose correctness rests on details such as an empty piece
upper-casing the separator. The user asks for a general mechanism over
one built-in per convention.

### 4.2 What the code does

`Checker::FUNCTIONS` (`lib/strata/checker.rb:27-28`) names the
catalogue and `call_type` (lines 381-397) types each call. The
functions themselves are lambdas in `Plan::FUNCTIONS`
(`lib/strata/plan.rb:104-128`), each giving its value or nil when it
fails (R39); `cat` checks the result size before it joins (line 118),
and `lower` and `upper` map ASCII letters with `tr` (lines 121-122).

### 4.3 The construction

R37 defines *occurrences* once, and both functions use them:

> The occurrences of a non-empty t in s are found from the left, each
> search starting where the last occurrence ends, so they never
> overlap. The *pieces* of s by t are the texts before the first
> occurrence, between each two and after the last; a piece may be
> empty. An empty t occurs nowhere, so s is its own one piece.

`replace` puts a text between the pieces; `capital` maps the first
character of each piece. Neither names a convention; the user composes
them, and each spelling is one expression (section 4.5). t and u are
text, not patterns, so decision 3's "no function takes a pattern"
stands.

`capital` never alters an occurrence of its separator, since it maps
only the first character of a piece. When the separator is a non-empty
text with no upper-case ASCII letter, as `_`, `-` and a space are,
`replace(capital(s, sep), sep, u)` replaces exactly the occurrences
`capital` found: a mapped character is upper case, so it can take part
in no occurrence, and every other character is as it was. An empty
separator has no occurrences for either function, but `replace` refuses
it (R39), so the composition does not apply to it. With an
upper-case letter in the separator a mapped character can complete an
occurrence that was not there: `capital("aAA", "AA")` is `"AAA"`, and
`replace("AAA", "AA", "_")` finds the occurrence at the start and is
`"_A"`.

### 4.4 The rules

**R37** gains the definition above and two entries:

* `replace(s, t, u)` is the pieces of s by t with u between each two:
  every occurrence of t replaced by u, the result not searched again.
  `replace("aaa", "aa", "b")` is `"ba"`, `replace("a_b", "_", "__")` is
  `"a__b"` and `replace(" a  b ", " ", "_")` is `"_a__b_"`. An empty t
  fails (R39), since an empty pattern is a mistake with no one meaning.
  A result over 65,536 bytes fails, as for `cat`; its size is known
  from the number of occurrences before any is replaced, so no call
  builds a long string to refuse it.
* `capital(s, sep)` is the pieces of s by sep, the first character of
  each non-empty piece mapped as `upper` maps it (ASCII only, decision
  2), with sep between each two. `capital("line_width", "_")` is
  `"Line_Width"`, `capital("a__b", "_")` is `"A__B"`,
  `capital("abab", "ab")` is `"abab"` (its three pieces are empty), and
  `capital("line_width", "")` is `"Line_width"`: an empty sep makes s
  one piece, so only its first character is mapped. It never fails and
  never changes length.

**R38** gains two rows: `replace` | 3 strings | string | yes, and
`capital` | 2 strings | string | no.

**R39** gains: `replace` has an empty t or gives a string over 65,536
bytes. The `Failure` names `:replace` and its three operands in order,
as `cat`'s names its operands.

**Decisions made here** gains the occurrence definition, the failing
empty t beside the meaningful empty sep, and `capital` on pieces. The
other reading, "the first character of s and the first character after
each occurrence of sep", differs only when that character begins an
occurrence and sep starts with a lower-case ASCII letter:
`capital("abab", "ab")` would be `"AbAb"`, changing the occurrences
themselves. On pieces, `capital` never changes an occurrence, which is
what makes the composition of section 4.3 hold.

**Implementation traps.** Ruby's `String#gsub` with a string
replacement reads `\0`, `\1` and `\\` in it, so u must not pass through
it as a template; `String#split` treats `" "` as any run of whitespace
and drops leading empty fields, and `split("")` splits into characters,
so neither function uses `split`; `upcase` maps letters beyond ASCII,
so the mapping is `upper`'s `tr`; and the size limit counts bytes, not
characters.

### 4.5 The spellings

Each is one expression over a snake_case name. For a symbol x the name
is `string(x)`:

```
relation ident(name: symbol).
relation spelling(name: ident, pascal: string, camel: string,
                  capitalised: string, plain: string).

spelling(name:, pascal:, camel:, capitalised:, plain:) if
    ident(name:), s = string(name),
    pascal = replace(capital(s, "_"), "_", ""),
    camel = replace(cat(lower(substr(s, 1, 1)), substr(capital(s, "_"), 2, length(s))), "_", ""),
    capitalised = capital(s, ""),
    plain = lower(s).
```

For `:line_width` the row holds `"LineWidth"`, `"lineWidth"`,
`"Line_width"` and `"line_width"`. Other separators are one more
`replace`: kebab case is `replace(s, "_", "-")`, a label
`replace(capital(s, "_"), "_", " ")`. A spelling needed as a symbol is
`symbol(...)` of the expression, failing as `symbol` fails (R39). `_`
holds no upper-case letter, so each `replace` above removes exactly the
separators `capital` found (section 4.3).

The camel expression lowers the name's first character and keeps the
rest of each word as written; it relies on the name beginning with a
letter, which every symbol name does (R7).

**Provisional.** That these expressions give exactly the second user's
spellings, in particular camel case with its first character lowered
and the rest of each word unchanged. The experiment: the second user
rewrites their recursive spellings with `replace` and `capital` and
compares the generated output byte for byte. If it cannot run, the
definitions above stand; a spelling that differs changes the
expression, not the functions.

**Not covered.** A name that is itself camel case: turning
`lineWidth` into `line_width` cuts at a letter's case, not at a
separator, and stays a recursive rule. The function that would serve
it, the inverse of `capital`, needs a decision on runs of capitals
(`HTTPServer`) and has no stated use.

### 4.6 Tests

Spec cases, each expectation written from R37 to R39:

* `replace`: the examples of section 4.4; no occurrence, giving s; a t
  longer than s; an empty s; a multi-character t; a u holding a
  backslash and a digit, `replace("x_y", "_", "\\0")` giving the four
  characters `x\0y`; a character beyond ASCII in s and in u; an empty t,
  a `Failure` with operation `:replace` and operands `[s, "", u]`; a
  result of exactly 65,536 bytes (32,768 `a` with t `"a"` and u `"aa"`)
  and one of 65,538 (32,769 `a`), the second a `Failure` with its three
  operands; a result of 65,540 bytes in 32,770 characters (16,385 `é`
  with t `"é"` and u `"éé"`), a `Failure`, beside 16,384 `é` giving
  exactly 65,536 bytes, accepted; a failing `replace` beside a false
  literal, dropped without a finding (R40).
* `capital`: the examples of section 4.4; `capital("__a__2b_", "_")`
  giving `"__A__2b_"`; `capital(" a  b ", " ")` giving `" A  B "`; a
  piece starting with a digit left as it is; an upper-case input left
  upper (`capital("FRAME_x", "_")` is `"FRAME_X"`);
  `capital("été_x", "_")` giving `"été_X"`; an empty s; a
  multi-character sep, `capital("ab-cd--ef", "--")` giving
  `"Ab-cd--Ef"`; `capital("aAA", "AA")` giving `"AAA"`, and
  `replace("AAA", "AA", "_")` giving `"_A"`, the limit of the
  composition.
* The four spellings of section 4.5 on `:line_width`.
* R38: each function with a wrong argument count and a wrong argument
  type, a `ProgramError`; a relation named `replace` beside a call of
  the function (R25).

One property test, paired with seeded failures. For generated s, t, u
and sep over a small alphabet holding `a`, `A`, `_`, `-`, a space,
`\`, `0` and `é`, with t not empty:

* `replace(s, t, u)` equals a reference written in the test as a
  literal scan (`String#index(t, from)` in a loop, each search starting
  where the last occurrence ends, the pieces joined by u), or the
  `Failure` when that is over 65,536 bytes; the scan returns s as its
  one piece for an empty separator before entering the loop, since
  `index("", from)` matches at every position and the loop would not
  end;
* `capital(s, sep)`, sep possibly empty, equals the same scan's pieces
  by sep, each non-empty piece's first character passed through
  `tr("a-z", "A-Z")`, joined by sep;
* for a non-empty sep holding no `A`, `replace(capital(s, sep), sep, u)`
  equals those capitalised pieces joined by u (section 4.3).

The seeded failures are a `replace` through `gsub` with u as a
template, which fails on the first u holding `\0`; a `replace` through
`split(t, -1).join(u)`, which fails on the first s with a leading space
and t `" "`; and a `capital` through `upcase`, which fails on the first
piece starting with `é`. The multibyte cap case fails an
implementation that counts the result in characters.

## 5. Parent clauses over any columns

### 5.1 The need

The second user nests many relations under an owner whose key is not
their first column: a relation `port(name, unit)` lives under
`unit(name)`, and `port` is itself a domain, so its values are its
first column (R13), and R11 orders its rows by that column first. The
owner cannot move to the front without changing every reference to
`port` and the order of generated output. R63 requires a parent
clause to name the declaration's first k columns, so such a relation
cannot declare its parent at all, and a block (section 6) cannot be
guided by it. Fewer relations have the owner's key leading, as `note`
under the two-column `part` of section 6 does.

### 5.2 What the code does

`Declarations#parent` (`lib/strata/declarations.rb`) refuses a clause
that names a column the declaration lacks, then one that names a column
twice, then one wider than the parent, and compares base types in the
clause's order, the clause's i-th column with the parent's i-th. It
looks no further at where the clause's columns stand in the
declaration. Everything after it treats a parent as a `Reference` of
the clause's columns, in the clause's order (`Parent#reference`):
`Declarations.references` lists it after the domain references;
`Relation#key_range` cuts each reference to its own leading columns
within the key; the `Dangling` check (`Evaluator#fit`,
`lib/strata/evaluator.rb`) reads the reference's columns in its order;
the forest check follows `relation.parent.relation`; and `parent_keys`
checks the parent's first k columns, which are the target's, not the
child's.

So the declaration's leading columns are no structure. R13's references are
already lists of any columns (a domain reference sits on any column),
R15's prefix is the reference's own leading columns, R17's range, R20's
`Dangling`, R44's nodes and R63's forest work per relation or per
reference, and R52 orders `Dangling` by the position of a reference's
first column and its width, whichever columns it holds. Nothing relies
on a parent's columns leading the declaration.

### 5.3 The construction

A parent clause names k distinct columns of its declaration, in any
position; the clause's order matches them to the parent's first k
columns. Nothing else changes: the reference, the key it needs on the
parent, the forest and the findings already speak of the clause's
columns.

```
relation unit(name: symbol).
relation port(name: symbol, unit: unit, width: 1..64)
    lone per name, in unit(unit).
relation wire(from: port, to: port).
```

`port`'s second column refers to `unit`'s first; `port` stays a domain
of its names, and its rows order by name.

**The mapping.** A clause `in r(c1, ..., ck)` matches the column it
names i-th, ci, to the i-th column of `r`. This is the one statement of
which child column meets which parent column, and every reader of a
parent uses it; the other designs point here:

* R63 compares the base type of ci with that of `r`'s i-th column, and
  requires `r`'s first k columns to be a declared key of `r`;
* a child row's values in c1 to ck, in the clause's order, are the
  first k values of the parent row it nests under, and a row with no
  such parent row is a `Dangling` whose `columns` are `[c1, ..., ck]`
  (R20);
* the parent's prefix within a key is the first j columns the clause
  names (R15);
* a block under a head of `r` fills ci of each inner fact with the
  head's i-th value (R21, section 6.3).

The child's declaration order plays no part in any of these; it still
orders the child's rows (R11) and its `Dangling` findings (R52), and
its first column still holds the values of a domain (R13).

### 5.4 The rules

* **R63.** A clause `in r(c1, ..., ck)`, k >= 1, makes `r` the
  relation's *parent*: a reference (R13) of the columns c1 to ck, in
  the clause's order, to `r`, so a row's values in c1 to ck, in that
  order, must be the first k values of some row of `r`, stated or
  derived (R20). c1 to ck are any k distinct columns of the
  declaration. Two refusals guard the columns, each a `ProgramError`
  of its own: some ci is not a column of the declaration; the clause
  names a column twice. The base-type refusal compares ci with the
  i-th column of `r`. A reader nests each child row under the parent
  row its values in c1 to ck name. The key on the parent, the forest
  and the key's message speak of `r`'s first k columns.
* **R13.** A relation's references end with its parent clause, a
  reference of the columns the clause names, in the clause's order, to
  its parent.
* **R15.** A parent's prefix within a key is the first j columns its
  clause names when those are key columns, so a key over a domain
  column that is the first column a wider parent clause names ranges
  over the domain's values that begin a row of the parent.
* **R17.** For a domain column c and no parent clause whose first
  column is c, the range of `some per c` is every value of the domain.
* **R20, R44, R50, R51, R52.** Unchanged. `Dangling#columns` is the
  clause's columns in the clause's order.

**Decisions made here** holds: a parent clause names any columns of
its declaration; the clause's order, not the declaration's, matches
them to the parent's key.

### 5.5 Tests

Spec cases, each expectation written from R13, R15, R17, R20, R52 and
R63:

* the `unit` and `port` declarations of section 5.3 accepted; a `port`
  row whose `unit` names no unit, a `Dangling` with columns `[:unit]`
  and target `:unit`;
* a two-column parent named in the order `(c3, c1)`, matched to the
  parent's first and second columns, its base types checked in that
  order: accepted when they agree, a `ProgramError` naming the pair
  when the declaration's order would have agreed and the clause's does
  not;
* a clause naming a column the declaration lacks, `in unit(typo)`, a
  `ProgramError` at the declaration naming `typo`; a clause naming a
  column twice, `in part(item, item)`, a `ProgramError` at the
  declaration naming `item`;
* clause order, declaration order and key order apart, in one fixture:
  `relation owner(tag: tags, ver: versions).` and
  `relation child(ver: versions, payload: string, tag: tags) in
  owner(tag, ver).`, with `tags` and `versions` one-column domains each
  holding a value no `owner` row uses. `some per tag` on `child` gives
  a `Missing` for each tag that begins an `owner` row and has no child,
  and none for the unused tag (the parent's prefix is its first named
  column, `tag`); `some per ver` gives a `Missing` for every version
  with no child, the unused one included (the parent's first named
  column is not in the key, so only `versions` ranges); `some per
  (ver, tag)` gives a `Missing` for each `owner` row with no child,
  its `key` `{ver: ..., tag: ...}` in the `per` clause's order; in a
  variant of its own, so it satisfies no `some` above, a child row
  whose tag and version are both held but name no `owner` row is a
  `Dangling` with `columns` `[:tag, :ver]` and target `:owner`; and
  `child`'s rows list ordered by `ver` first (R11);
* a one-column parent on a non-first column that is also typed by a
  different domain: a row missing from both dangles twice, the domain's
  `Dangling` first (R52);
* `some per unit` on `port`: a `Missing` for each unit with no port;
  with `unit` also typed by a domain other than the parent, the range
  is the values both hold (R15);
* parents through non-first columns leading back round, a
  `ProgramError` (R63's forest);
* a parent with no key over its first k columns, the existing
  `ProgramError` and message, for a clause on non-first columns.

Seeded failures: comparing base types in declaration order fails the
`(c3, c1)` case; taking a filter's prefix from the declaration's
leading columns instead of the reference's fails the `some per unit`
range case with a `Missing` for a value the parent does not hold, and
the `owner` fixture's `some per ver` case with no `Missing` for the
unused version; a `Dangling#columns` in declaration order fails the
fixture's `[:tag, :ver]`; a check for repeated columns alone, with the
unknown-column check dropped, fails the `typo` case, which then reaches
the base-type comparison with no column.

## 6. Blocks guided by the parent clause, and nested blocks

### 6.1 The need

A child relation names its owner by one or more columns, recorded as
its parent clause: a note under a part of an item is
`note(item, part, text) in part(item, part)`, and a port under a unit
is `port(name, unit, width) in unit(unit)`. A block fills only the
first column, so each inner fact repeats the rest of the owner's key,
or the port, whose owner is not its first column, cannot sit in its
owner's block at all. And a block cannot hold a block, so a three-level
nesting (an item, its parts, their notes) is written as two separate
blocks that repeat the middle key.

### 6.2 What the code does

R21 fills the first column only and refuses a block inside a block.
`Parser#block` (`lib/strata/parser.rb:255-263`) reads inner atoms each
ended by `.`; `FactReader#block` (`lib/strata/fact_reader.rb:101-106`)
does the same without a syntax tree. `Facts.of`
(`lib/strata/program.rb:104-112`) turns a `Syntax::Block` into a
`Stating` whose `inner` is a list of Statings, `Facts#call` (lines
123-128) gives the head's row then each inner fact's, and
`Facts#inner_row` (lines 133-137) adds the head's first value under the
inner relation's first column, raising `ProgramError` when the inner
fact gives that column. A relation's parent clause is
`Relation#parent`, a `Parent` with `relation` and `columns`
(`lib/strata/declarations.rb:37-40`). `Syntax::Block#to_s`
(`lib/strata/syntax.rb:62-64`) prints one level, and `Syntax.print`
(line 116) prints statements by their `to_s`. `Statements.source`
(`lib/strata/statements.rb:29-35`) prints statements given as Syntax
nodes before the parser reads them.

### 6.3 The construction

An inner fact takes from the head immediately enclosing it what its
declaration says it shares with that head. When the head's relation is
the inner relation's parent, that is the columns the parent clause
names, c1 to ck, ci taking the head's i-th value, wherever c1 to ck sit
in the inner relation. Under any other head (the inner relation has no
parent, or its parent is another relation) it is the first column,
taking the head's first value. Blocks nest, each level taking from the
level above.

```
relation item(name: symbol).
relation part(item: item, name: symbol, title: string)
    lone per (item, name), in item(item).
relation note(item: item, part: symbol, text: string)
    in part(item, part).

item(name: :manual) {
  part(name: :setup, title: "Setup") {
    note(text: "Read the whole part first.").
    note(text: "Keep the old file.").
  }
  part(name: :use, title: "Use").
}

unit(name: :alu) {
  port(name: :a, width: 32).
  port(name: :carry, width: 1).
}
```

`part` takes `item` from `item` (its parent, k = 1); `note` takes
`item` and `part` from `part` (its parent, k = 2); `port` takes `unit`,
its second column, from `unit` (its parent). The first block states
`item(:manual)`, two `part` rows and two `note` rows under
`(:manual, :setup)`.

This adds no declaration syntax and no concept: it reads a clause R63
records, and R63 guarantees the head has at least k columns whose base
types are those of c1 to ck. A row stated inside its parent's block
names the head's row, which the block itself states. In a model with
no findings each child row nests under exactly one parent row (R63);
data that breaks the parent's key is a `Duplicate` of the parent. Its
node is then unclean, and R50 qualifies what follows as section 1
does: a child in another node is skipped, its inner facts still
statements but its rows unchecked, and a child in the parent's own
node is checked in full beside it.

The parent rule applies only when the head's relation is the inner
relation's parent, so every block whose head is not the parent keeps
the one-column reading: a block under a domain value, a grandchild
written directly under its grandparent, and a relation in a one-column
block whose head is not its parent (its parent being, say, a two-column
relation) all take their first column from the head's first value. No
program needs a parent clause to use a block.

**The traversals.** Blocks are read, printed and expanded without Ruby
recursion, each by one loop over an explicit stack, so no Ruby stack
depth depends on how deep blocks nest, and the depth limit is checked
in one place, the parser:

| Path | Walk | Depth |
|---|---|---|
| `Parser#block` | one loop over a stack of open blocks: an inner head followed by `{` pushes, `}` pops and appends the finished block to the one below | records the `LimitError` when a 33rd block opens and reads on to the end of the source |
| `FactReader#statements` | one loop over a stack of open heads, emitting each fact as it is read | gives up (`unread`) when a 33rd opens, so `Parser` reads the source and raises |
| `Syntax.print`, which `Syntax::Block#to_s` and `Statements.source` use | one loop over a stack of what is still to write, each a node or the mark of a closing brace with its depth: a block pushes its closing mark, then its inner facts above it, so its brace is written after them; each line is indented two spaces per enclosing block, at most 64 | none: the parser of the printed text checks it |
| `Facts.of`, `Facts#call` | `Facts.of` flattens the tree into the expanded statements, each `Stating` naming its enclosing head by how many statements back it is (section 6.5); `Facts#call` is one pass over that list, each head's row computed before its inner facts' | none: the parser has bounded the tree |

**The printed size.** The printer indents a line two spaces for each
block around it up to 32 blocks, the deepest an accepted source holds
(R59), and 64 spaces for every line deeper. Each node then prints to
its own text and a bounded number of bytes more (at most 64 spaces on
each of its one or two lines, a `{` or `}`, and the line feeds), so the
printed text is linear in the size of the tree the caller built.
Indentation that grew with depth would make the text quadratic: a
chain of 10,000 heads would print about 200 MB of spaces before R1 or
R59 could refuse it. The cap keeps each limit in its one
place, R1's size in `Source.from_text` and R59's depth in the parser,
and adds no error to the printer; the alternative, counting R1's size
as the text is written, would check R1 in a second place to guard a
growth the cap removes. Lines past the 32nd level are never part of an
accepted source, so their indentation is never read back.

A tree built in Ruby and given as `statements:` is printed in full by
the loop, however deep, and the parser of the printed text raises the
located `LimitError` at the relation name of the 33rd head, in the
source `(statements)` (R51). A printed text past R1's size limit, as a
deep tree whose heads hold long strings prints, is a `SourceError`
first, by R46's stage order. `Statements.verify`, which
compares the given tree with the parsed one by Ruby's own recursive
`==`, runs only after the parser accepts the text. A given block more
than 32 deep can still print to accepted text when its names hold text
of their own that hides its braces in a text block; it differs from
every parsed statement, so `verify` refuses it, found by a loop, before
comparing, and compares by recursion only blocks at most 32 deep. All
of this holds for a tree whose members are each of the kind the parser
builds; a member of another kind, such as a block given as a block's
head or as a fact's atom, prints and compares by Ruby's own recursion,
as an expression does (`TODO.md`).

The flat list of expanded statements is also the invariant of section
1 as data: `Facts#call` sees no block, only facts that name their head.

### 6.4 The rules

**R21, rewritten:**

> A fact followed by `{` instead of `.` is a block head: it states its
> row, and the statements up to the matching `}` are its inner facts,
> each a fact or itself a block head. An inner fact takes some columns
> from the row of the head immediately enclosing it and gives every
> other column (R19). When the head's relation is the parent (R63) of
> the inner fact's relation, the inner fact takes the columns its
> parent clause names, c1 to ck, ci taking the head's i-th value. Under
> any other head it takes its first column, which takes the head's
> first value. An inner fact that gives a column it takes raises
> `ProgramError`, located at the inner fact, whose message names that
> column (the first in column order when it gives several); any
> statement other than a fact or a block inside the braces raises
> `ParseError`. A block may be empty. The values taken are checked
> against the inner relation's columns like any other value (R20).
> Blocks nest at most 32 deep (R59).

The message keeps its form, naming the inner relation and the column,
so a reader can delete the column without reading the declarations:

```
(text):5:5: an inner fact of note takes part from its block
```

**R59** gains: a block head with 32 blocks around it raises
`LimitError`, located at its relation name, while the source holding it
is read, whether it is a rules source, a facts source or the text of an
edit (R64). Its first sentence's "while the program or the query is
built" names the database and the edit as well. Its last sentence
gains: blocks are read, printed and expanded with no Ruby recursion;
the block limit bounds the syntax trees Strata builds and returns,
whose `==`, `hash` and `inspect` are Ruby's own and recursive. Like the
other limits of R59 it is structural, not derived from the program: a
parent chain may be longer than 32 (its deeper levels are written as
separate blocks or flat), and the first-column rule lets blocks nest
outside the parent forest. The second user's deepest nesting is a few
levels, and they confirm 32 is ample.

**R46** is unchanged: a `ParseError` anywhere in the sources, inside
the 33rd block included, wins over the `LimitError` of R59, because the
parser reads on past the limit.

**R64**'s stage list "(`SourceError`, then `ParseError` or the
`LimitError` of R8, then `ProgramError`)" becomes "... the `LimitError`
of R8 or R59 ...".

**Decisions made here** gains: the columns an inner fact takes are read
from its parent clause and not declared on the block; under a head that
is not its parent it takes its first column; blocks nest to the depth of
the expression limit, and every walk over blocks is a loop over an
explicit stack. The alternatives weighed for filling are kept there
with their reasons:

* **Fill from the head relation's key** (the second user's suggestion).
  A head's key says which of the head's columns identify its row, not
  which of the inner relation's columns hold them. By position, a head
  keyed by one column fills the inner fact's first column, which for
  `port(name, unit)` is the wrong one; a head keyed by two columns that
  is not the inner relation's parent fills two columns that refer to
  nothing, silently whenever their base types happen to agree. By name,
  `unit`'s key column `name` meets `port`'s own `name`, again the wrong
  one, and every rename of a column would change what a block means.
  The parent clause is the one statement of which inner columns name
  which head columns, and a head that is not the parent keeps the
  first-column rule unchanged.
* **Require the parent columns to lead the declaration.** A relation
  that is a domain takes its values from its first column and R11
  orders its rows by it, so its owner cannot come first (section 5.1).
* **A column list written at the head.** It states again, at every
  block, what the declaration states once.

Unchanged, and why:

* **R11.** Columns stay in the order the output wants; that is the
  point.
* **R22.** Statements count in text order, which for nested blocks is
  each head before its inner facts and a nested block's facts before
  the facts after it. A head stated twice, as when one block is split
  into two, is `Restated` at the second.
* **R46.** A block still expands to flat facts (section 1).
* **R51.** An inner fact is located at its relation name, at any depth.
* **R61.** `Strata.dump` stays flat.
* **R64's reading of blocks** (its stage list gains R59, above). An
  edit from text reads blocks with the same reader, so it nests with no
  rule of its own; each text's inner facts take from the heads of that
  text (section 6.5). A head is a fact statement there too:
  wrapping new inner facts in a head the database already states
  raises the `RowError` "an edit adding a row already stated changes
  nothing" at the head, where the same text as a facts source gives a
  `Restated` at the head. An edit that adds children to a stated parent
  writes them as flat facts.

**One incompatibility, loud.** A block under a head of its parent whose
parent clause has k >= 2, and whose inner facts give columns c2 to ck,
raises `ProgramError` under R21 as written above, naming the column.
Where the value equals the head's, the fix is deleting it; where it
differs, the fact states a row under another parent from inside this
one's block, which is almost certainly a mistake. A block whose head is
not the inner relation's parent keeps the first-column reading. A
block inside a block, a `ParseError` under the one-level R21, is read
as a nested block.

**Limitation.** An inner fact takes columns only from its parent or,
by the first-column rule, from any head into its first column. A child
whose owner is named by columns that are not its parent clause, such as
a second owner beside its parent, writes those columns in each inner
fact, or is written flat.

### 6.5 Implementation

* `Syntax::Block#facts` holds atoms or Blocks. `Syntax.print` writes
  statements with the loop of section 6.3, each level indented by two
  more spaces down to 32 levels and no further, an inner Block without
  a `.`; `Syntax::Block#to_s` calls it. An inner element that is neither an atom nor a Block raises
  `ProgramError`, as `Statements.source` does for a stray statement.
* `Parser#block` and `FactReader#statements` read an inner head followed by
  `{` as a nested block, with the stacks and the limit of section 6.3.
* `Stating` loses `inner` and gains `head`, the distance back from the
  inner fact to the enclosing head's Stating in the list of expanded
  statements, at least 1, nil at the top. A block lies within one
  source, so a distance never leaves the statements of its source, and
  a list of one source's statements means the same wherever it sits:
  the list a single `Facts#call` maps (every expanded statement of the
  rules sources of a program, of the facts sources of a database, or
  of the texts of one edit, in source order and then text order) is
  the concatenation of per-source lists, correct by construction.
  `Facts.of` builds it from the parsed statements of all the sources;
  `FactReader.read` has each source's reader build a list of its own
  and concatenates them. A position counted from the front of a list
  would hold only for a list that starts where `Facts#call`'s does,
  which every producer would have to arrange by sharing one list.
  `Facts#call` maps the list in order and finds a head's row the
  distance back among the rows mapped so far, so each head's row exists
  when its inner facts need it.
* `Facts#inner_row` takes the enclosing head's row: the parent clause's
  columns when `relation(stating).parent&.relation` is the head's
  relation, matched in the clause's order to the head's first values;
  else the inner relation's first column and the head's first value.

### 6.6 Tests

Spec cases, each expectation written from R20, R21, R22, R46, R50,
R59, R63 and R64:

* the first-column rule (the cases "inner facts take the head's first
  column" and "the value an inner fact takes is checked against its own
  column", unchanged) under a head that is no parent and under a
  one-column parent head;
* a relation in a one-column block whose head is its first column's
  domain and not its parent, its parent a two-column relation: it
  takes its first column from the head;
* k = 2 and k = 3 taken from the head, the rows checked;
* the `port` block of section 6.3: `unit` filled in the second column;
* a child whose parent columns are named differently from the parent's
  and sit after its own key, `step(text, of_item, of_part) in
  part(of_item, of_part)` under a `part` head;
* an inner fact giving a taken column: the first, and a later one, each
  a `ProgramError` at the inner fact naming the column;
* a child whose parent is not the head, taking its first column and
  giving the rest; a grandchild under its grandparent's head, the same;
* the three levels of section 6.3, its rows and the `Restated` order of
  an inner fact stated twice at the third level;
* the `item(:manual)` block split into two blocks, one for each `part`:
  a `Restated` at the second `item` head, and `part` and `note` in
  `skipped` (R50); the merged block, no finding; a variant whose two
  blocks each state the same `note`, still a `Restated` at the second
  `note` when merged; the split block again with the rule
  `item(name: x) if part(item: x).`, which puts `item` and `part` in
  one node, and one `part` written with `title: 1`: the same
  `Restated`, `part` checked in full and not in `skipped`, so its
  `Misfit` is reported, and `note`, in a node of its own, in
  `skipped`;
* two `part` rows with one `(item, name)` and different titles, each a
  block with a `note`: the `Duplicate` of `part`, and `note` skipped;
* two sibling `part` blocks written in both orders: the same rows, in
  R11 order;
* a block inside a block, read as nested: `cite(line: 10) { note(text:
  "x"). }` under an `entry` head, where `note` has no parent, so `note` takes `cite`'s
  first value `:r1` as its integer `line` and gives a `Misfit` at the
  inner fact;
* an empty nested block, stating its head;
* a taken value that misfits the inner column (R20);
* 32 nested heads accepted, a 33rd a `LimitError` at its relation
  name; a 33rd followed by a `ParseError` later in the source, the
  `ParseError`; a `ParseError` inside the 33rd block, the
  `ParseError`;
* a rule and a declaration inside a nested block, each a `ParseError`;
* a nested block in a facts source, and in an edit from text whose
  heads are new: the rows added;
* two facts sources, the first `unit(name: :a) { port(name: :x, width:
  1). }`, the second `unit(name: :b) { port(name: :y, width: 2). }`:
  the `port` rows `(:x, :a, 1)` and `(:y, :b, 2)`, no finding; the
  same two texts as one edit, `db.with(text: [t1, t2], name: ["one",
  "two"])`, of a database that states neither unit: the same rows
  added. The fact reader's test also reads each source into a list of
  its own, by the reader and by `Parser` and `Facts.of`, and maps the
  concatenation to the same rows. Its seeded failure is a reader that
  names a head by its position from the front of its source's list
  instead of its distance back, which gives the second source's inner
  fact the first source's head and which the reader agreement test
  reports on this case and on random ones;
* an edit from text named `more` with 33 nested heads, a `LimitError`
  located in `more` at the 33rd head; the same with a `ParseError`
  after it, the `ParseError`;
* an edit from text wrapping a new inner fact in a head the database
  states: a `RowError` at the head; the same text given as a facts
  source: a `Restated` at the head and the inner fact's row stated.

Unit tests (`test/test_strata_statements.rb`, `test/test_strata_front.rb`):

* a nested `Syntax::Block` given as `statements:`, its printed text
  parsing back to an equal tree;
* a chain of 10,000 `Syntax::Block` nodes built in Ruby by a loop and
  given as `statements:`, each head `c(n: 1)`: its printed text, under
  2 MB and so under R1, gives a `LimitError` located at the 33rd head
  in `(statements)`, and no `SystemStackError`; the printed source is
  the chain's `to_s` followed by a line feed;
* source size first: a chain of 300 heads, each `c(s: "...")` with a
  string of 65,536 `a`, so the printed text, about 19.7 MB, passes R1's
  16,777,216 bytes: a `SourceError` naming `(statements)`, not the
  `LimitError` its 33rd head would give;
* a Block whose facts hold a `Syntax::Rule`, a `ProgramError`;
* the message of a column given twice names the column.

Seeded failures: a recursive `Syntax::Block#to_s` fails the 10,000-deep
case with `SystemStackError`; a printer whose indentation grows past 32
levels fails it with a `SourceError`, its text about 200 MB; a parser
that raises at the 33rd block instead of recording fails the case with a
`ParseError` inside the 33rd block.

One property test, with seeded failures. For generated parent chains
of widths 1 to 3, with parent columns both leading and after the
child's own columns, and generated nested blocks up to four deep,
including children under a head that is not their parent, heads
repeated in split blocks and inner facts repeated, the test generates
from the same tree the nested text and the flat text that states each
expanded statement once per occurrence, with its taken columns written
out, in the same order. Both are facts sources beside one rules source
holding the declarations and rules, and both are accepted, since the
nesting stays within R59 (section 1). Locations are compared through
one map: a location at a fact maps to its occurrence ordinal, the
position of its expanded statement in the expansion (in the nested
text) or of its fact in the flat text; a location in the rules source,
at a declaration (`Duplicate`, `Missing`) or a rule (a finding of a
derived row), maps to itself, as both runs share that source. Then:

* the rows, and the `skipped` lists, are equal;
* the findings are equal counted with multiplicity, compared with their
  `location` and `Restated#first` removed (as tallies);
* with every `location` and every `Restated#first` mapped, the two
  findings lists are equal, order included.

The seeded failures are a fill that takes the parent clause's columns
whatever the head is, which fails on the first generated child under a
head that is not its parent, and a flat text that writes a repeated
head once, which fails on the first tree with a split block.

The fact reader's agreement test gains nested blocks and parents on
columns after the child's own; its rules gain a parent chain. Its
seeded failure is a reader with no depth limit, which reads a 33-deep
source that `Parser` refuses.

## 7. Requests declined

### 7.1 No column filled from block order (R46)

The request: inner facts omit a position column and receive 1, 2, 3 in
block order, so inserting a fact needs no renumbering and no
constraint checks that positions are dense.

Declined. R46 says the rows of every relation do not depend on the
order of statements; this would be its first exception in the rows,
in the files edited most. A facts file could no longer be sorted,
split or merged after a conflict without changing its model. Splitting
one block into two restarts the count at 1, a `Duplicate` under
`lone per (owner, position)` and two interleaved sequences without it.
`Strata.dump` (R61) and edits from Ruby (R56) must still write the
number, so the column would be both given and filled, and an edit from
text (R64) could not say "between the second and the third".

Most positions in the second user's tables are values, such as an
index or a bit number: stated as written, meaningful on their own, and
not the block order's to give. The rest only order their group, and
for those a stated number with gaps (10, 20, 30) lets an insertion take
a free number between neighbours without touching the others. Gaps
postpone renumbering rather than remove it: an insertion between 10
and 11 renumbers the group. Where the output prints a dense number for
such a group, it is derived:

```
relation part(item: item, name: symbol, position: 1..999, title: string)
    lone per (item, name), lone per (item, position), in item(item).
relation part_number(item: item, name: symbol, n: 1..999).

part_number(item:, name:, n:) if
    part(item:, name:, position: p),
    n = count { part(item:, position: o), o <= p }.
```

With positions unique in a group, as `lone per (item, position)`
makes them, `n` runs 1 to the group's size with no gap and no repeat,
so no constraint checks it. Without that clause, tied positions all
get the rank of the last of them. The `count` costs steps quadratic in
a group's size (R60), about 10,000 for a group of 100 against a
default of 100,000,000. design.md section 4 shows this once as the way
to state an order-only sequence.

### 7.2 No statements-only mark (R23)

A clause marking a relation as one that only the program's rules
source, or a tool, may state is declined, and R23 stays wide: a facts
source and an edit may state a row of any relation, so the two obey
one rule (design-parents-and-symbols.md section 6.1), and negative
tests add rows to relations the rules state, which a mark would
forbid. Which file may state which row is a tool's policy, and the same
relation can be a facts file's in one project and a tool's in another,
so a declaration cannot carry the answer. A tool built on Strata that
writes some relations itself keeps the list of relations it owns in
its own configuration and checks its writes against it.

### 7.3 No row-producing built-in, convention functions, `rank` or `join ... by`

* **`split` or any built-in that produces rows.** Assignments and
  aggregates already bind a variable without a relation, but each
  binds one value per binding. A `split` gives several bindings for one
  input: a literal that multiplies bindings without being an atom,
  with a binding precondition (R28, R42), a third planner step kind,
  pieces counted as steps (R60), and no row to show in a violation's
  `rows` (R48). Each later rule about what produces bindings would have
  to remember it.
* **`camel` and `pascal`.** Closed: a third convention is a third
  function. `replace` and `capital` give both and more (section 4.5).
* **`rank`.** `n = count { r(k:, x: o), o <= x }` is the same length
  and is the idiom of section 7.1, with its behaviour on ties.
* **`join(w by k, sep)`.** `join` (R65) writes its values in R11
  order, which is what keeps its result independent of statement order
  (R46). Joining split pieces back in their own order would need that
  order as a column and `join ... by` to follow it; `replace` and
  `capital` rewrite the string in place and never take it apart, so
  the spellings need neither. It stays left out as in
  design-join-and-named-edits.md section 1.

## 8. Concurrency and failure

None of the changes has state of its own. Labels, folded blocks, parent
clauses and nested blocks act while a program, a database or an edit is
built, on values that are frozen once built. `replace` and `capital`
are pure functions in a plan; a failing `replace` fails its binding as
every failing operation does (R40). Building meets errors in R46's
stage order: a blank line in a folded block and a malformed nested
block are `ParseError`s; a block past the depth limit is a `LimitError`
that a `ParseError` anywhere in the sources beats; a parent clause
naming a column the declaration lacks or a column twice, and an inner
fact giving a taken column, are `ProgramError`s; in an edit from text,
a head the database already states is the edit's `RowError`, after all
of those. No walk over blocks uses Ruby recursion, and the printer's
indentation stops growing at the depth limit (section 6.3), so a deep
tree built in Ruby prints to text linear in its size and ends in R1's
`SourceError` or the located `LimitError`, never in `SystemStackError`
or a text quadratic in its depth.

## 9. Order of work

Five packages, landed in the order given. The fourth comes before the
fifth, which reads parent clauses over any columns; the third and the
fifth both extend the fact reader's agreement test, so the fifth builds
on the third's values. Each is one reviewed commit with its LANGUAGE.md
rules, its entries in "Decisions made here", its spec cases
(expectations from the reference, not the engine), its unit and
property tests with their seeded failures, and the matching edits to
design.md. During development each runs only its own tests; the full
suite runs once per package before its commit, on the Ruby floor and
the current Ruby.

1. **Several constraints under one label** (section 2). Rules R47 and
   R50. Drop the check that labels are distinct, list each skipped name
   once, rewrite the R47 spec case, add the cases and unit tests of
   section 2.5. Decision 13 of LANGUAGE.md stands. The decision of section 7.2 (no
   statements-only mark) enters "Decisions made here" here, as text
   only.
2. **`replace` and `capital`** (section 4). Rules R37, R38, R39.
   Checker catalogue and types, the two lambdas with the occurrence
   helper, the spec cases and the property test of section 4.6. Design
   edits: the catalogue in design.md section 4, and the spellings of
   section 4.5 as an example.
3. **The folded block** (section 3). Rule R8. The fold in
   `text_block`, the spec cases and the reader's agreement values of
   section 3.5. Design edits: design.md section 4 ("Values") and
   decision 9.
4. **Parent clauses over any columns** (section 5). Rules R13, R15,
   R17, R63. The check in `Declarations#parent` and its base-type
   comparison in clause order, with the unknown-column and
   repeated-column refusals kept apart; the cases of section 5.5.
5. **Parent-guided nested blocks** (section 6). Rules R21, R59 and
   R64. Regression cases first, failing on the tree before the change:
   k = 2 taken from a parent head, a parent on a later column, and three
   levels nested, and the two-source case of section 6.6. Then `Syntax`
   and its printer with its capped indentation, both readers with the
   depth limit, the flat `Facts` over one statement list for all
   sources, and the tests of section 6.6. Design edits: the limits of
   design.md section 7.4, and the order-only sequence idiom of section
   7.1 above with its decision.

## 10. Decisions taken with the owner

1. **Parent clauses over any columns** (section 5), changing R63, R13,
   R15 and R17. The prefix rule guards no structure (section 5.2), the
   second user's domains cannot put their owner first, and without it
   those relations have no parent clause and their blocks no guide.
2. **A head in an edit from text that the database already states**
   stays the edit's `RowError` (R64's rule for it unchanged; its stage
   list gains R59's `LimitError`, section 6.4), so an edit adds
   children to a stated parent as flat facts, which carry every column
   anyway (section 6.4). Letting such a head state nothing and only
   guide its inner facts would make a block head mean two things.
