# Strata

Strata is a stratified Datalog engine written in Ruby and run in the
process that uses it. Every relation is declared with named, typed
columns, and the declaration is the schema, the row class and the
loader's column list at once: a fact in a file, a row a rule derives and
a row a finding quotes are all the same Ruby `Data`. A database is an
immutable value; checking it returns structured findings (violations,
misfits, dangling references, duplicates, missing rows, restated facts,
failed expressions) instead of text on standard error.

Statements read like Ruby: values are Ruby literals, rules are
`head if body.` and constraints `forbid label if body.`. The language is
specified rule by rule in [LANGUAGE.md](LANGUAGE.md); the design and its
reasons are in [docs/design.md](docs/design.md).

## Example

```ruby
require "strata"

program = Strata.program(text: <<~DL)
  relation device(id: symbol, base: 0o0..0o77777777).
  relation register(id: symbol, device: device, offset: 0..63).
  relation address(register: register, value: 0o0..0o77777777) one per register.

  address(register: r, value: b + o) if
    register(id: r, device: d, offset: o), device(id: d, base: b).

  forbid shared_address if
    address(register: r, value: a), address(register: s, value: a), r < s.
DL

facts = <<~DL
  device(id: :iob, base: 0o764100).
  register(id: :mouse_y, device: :iob, offset: 4).
  register(id: :mouse_x, device: :iob, offset: 6).
DL

model = program.database(text: facts).check!
model.rows(:address).map(&:to_h)
# => [{register: :mouse_x, value: 256070}, {register: :mouse_y, value: 256068}]  (Ruby 3.4 inspect)

report = program.database(text: facts + "register(id: :clock, device: :iob, offset: 6).\n").check
puts report
# (text):8:1: constraint shared_address holds: r: :clock, a: 0o764106, s: :mouse_x
report.findings => [Strata::Violation[label: :shared_address, bindings: { r: :clock, s: :mouse_x }]]
```

`check` never raises for bad facts; `check!` returns the model or raises
`Strata::Rejected` with the findings. A finding quotes an integer in the
base its column's interval is written in.

## Status

Strata has the language reference with its hand-written spec cases,
the front end (source to a checked, stratified program) and the
evaluator (semi-naive, per stratum, with findings) and the Ruby
interface of docs/design.md section 5: edits that return new databases,
row access by pattern, queries, `Strata.dump`, and programs built from
Syntax nodes. Open work is in [TODO.md](TODO.md).

Strata does not defend against hostile programs or data. Its evaluation
limits, a cap on derived rows and a step count, are runaway guards that
stop a wrong rule with an error naming it, and its structural limits
keep Ruby itself safe; bounding resources against adversarial input is
a non-goal, so run untrusted input under operating-system limits
(LANGUAGE.md R60, docs/design.md section 7.4).

## Development

Ruby 3.2 or later, standard library only.

```sh
rake test         # the Minitest suite
rake check-ascii  # source files are ASCII-only
rake              # both
```

Strata started inside [lispm-unkernel](docs/design.md#1-origin-and-first-user),
its first user. [CLAUDE.md](CLAUDE.md) is the working agreement.

## Licence

MIT; see [LICENSE](LICENSE).
