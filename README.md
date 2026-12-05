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

Parts 1 to 3 are built: the language reference with its hand-written
spec cases, the front end (source to a checked, stratified program) and
the evaluator (semi-naive, per stratum, with findings). Next the
evaluator is simplified to the threat model below, and then comes part
4, the Ruby interface (edits that return new databases, row access by
key, queries, `Strata.dump`); see [TODO.md](TODO.md). The interface is
not stable before part 4 lands.

Strata does not defend against hostile programs or data. Its evaluation
limits are runaway guards that catch a wrong rule, and its structural
limits keep Ruby itself safe; bounding resources against adversarial
input is a non-goal, so run untrusted input under operating-system
limits. The reference and the design are being brought in line with
this model (TODO.md).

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
