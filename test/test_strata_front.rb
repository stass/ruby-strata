# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "pathname"
require "rbconfig"
require "tmpdir"
require_relative "../lib/strata"
CASE_FILES = Dir[File.join(__dir__, "spec", "cases_*.rb")].sort.freeze unless defined?(CASE_FILES)
CASE_FILES.each { require _1 }

# Test-only lexers, each folding R8's folded text block wrongly in one
# way: the seeded failures of the folded-block spec cases.
module StrataWrongFolds
  # Trims a folded line's trailing whitespace only.
  class TrailingTrim < Strata::Lexer
    private

    def fold(lines, indentation:) = lines.map { |line, line_number| unindent(line, indentation:, line_number:).rstrip }.join(" ")
  end

  # Trims a folded line before checking it, leaving no indentation to check.
  class TrimFirst < Strata::Lexer
    private

    def fold(lines, indentation:) = lines.map { |line, line_number| unindent(line.strip, indentation: "", line_number:) }.join(" ")
  end

  # Checks the size of each joined literal instead of the joined value:
  # Lexer#string with its one size check moved into the loop.
  class SizeEach < Strata::Lexer
    private

    def string
      text = +""
      loop do
        before = text.bytesize
        @scanner.check(TRIPLE_QUOTE) ? text_block(text) : quoted(text)
        @limit_error ||= Strata::LimitError.new("string too long", at: token_at) if text.bytesize - before > STRING_LIMIT
        break unless @scanner.check(JOINED)

        skip_trivia
      end
      text.freeze
    end
  end
end

# The front end of Strata (docs/design.md section 7.1): source text
# to a checked, stratified Program. The spec cases test the language; this
# file tests the front end's own properties: the tree prints back to text
# that parses to it, refused column names build no class, hostile input
# raises a Strata error within the limits, and the library requires
# nothing outside the Ruby standard library.
class TestStrataFront < Minitest::Test
  LIB = File.expand_path("../lib", __dir__)
  STDLIB = %w[strscan].freeze # the standard libraries lib/ may require
  CASES = StrataSpec.constants.grep(/_CASES\z/).flat_map { StrataSpec.const_get(_1) }.freeze
  PRINT = ->(tree) { Strata::Syntax.print(tree) }

  # The round trip of one source: nil when parsing the printed tree gives
  # the tree back and printing is a fixed point, otherwise the difference.
  def round_trip_problem(text, printer: PRINT)
    tree = Strata.parse(text)
    printed = printer.call(tree)
    again = Strata.parse(printed)
    return nil if again == tree && PRINT.call(again) == PRINT.call(tree)

    "printed as #{printed[0, 200].inspect}"
  rescue Strata::Error => e
    "printed text does not parse: #{e.message}"
  end

  # What a lexer reads from a source: its string tokens' values, or the
  # error it meets, as a spec case's expectation for a one-string source
  # is written by lexed_expectation.
  def lexed(text, lexer:)
    reader = lexer.new(Strata::Source.new(name: "(text)", text:, order: 0))
    strings = []
    until (token = reader.take).kind == :end
      strings << token.value if token.kind == :string
    end
    reader.limit_error ? [:LimitError] : [:strings, strings]
  rescue Strata::ParseError => e
    [:ParseError, [e.location.line, e.location.column]]
  end

  def lexed_expectation(expect)
    case expect
    in { rows: { a: [{ x: }] } } then [:strings, [x]]
    in { error: :LimitError } then [:LimitError]
    in { error: :ParseError, at: } then [:ParseError, at]
    end
  end

  def parses?(text)
    Strata.parse(text)
    true
  rescue Strata::SourceError, Strata::ParseError, Strata::LimitError
    false
  end

  def test_every_case_rules_source_prints_back_to_its_tree
    sources = CASES.flat_map { Array(_1.rules) }.uniq.select { parses?(_1) }
    assert_operator sources.size, :>, 150
    problems = sources.filter_map { |text| round_trip_problem(text)&.then { "#{text[0, 80].inspect}: #{_1}" } }
    assert_empty problems, problems.join("\n")
  end

  def test_the_round_trip_check_catches_a_printer_that_loses_a_base
    text = "relation a(x: 0x0..0xff).\na(x: 0x1f).\n"
    assert_nil round_trip_problem(text)
    decimal = ->(tree) { PRINT.call(tree).gsub(/0x(\h+)/) { Regexp.last_match(1).to_i(16).to_s } }
    refute_nil round_trip_problem(text, printer: decimal)
  end

  # R8: each folded-block case the design pairs with a wrong fold meets
  # its expectation under the lexer and misses it under that fold.
  def test_the_folded_block_cases_catch_a_wrong_fold
    {
      "a folded block trims further indentation and trailing spaces and tabs and keeps inner runs of spaces" =>
        StrataWrongFolds::TrailingTrim,
      "a folded block checks the indentation before trimming, so spaces do not match a tab" => StrataWrongFolds::TrimFirst,
      "the 65,536-byte limit counts a folded block joined with a quoted literal" => StrataWrongFolds::SizeEach
    }.each do |title, wrong|
      kase = CASES.find { _1.title == title }
      wanted = lexed_expectation(kase.expect)
      assert_equal wanted, lexed(kase.rules, lexer: Strata::Lexer), title
      refute_equal wanted, lexed(kase.rules, lexer: wrong), title
    end
  end

  # R21: the message names the column the inner fact gives and takes, so
  # a reader can delete it without reading the declarations; the first in
  # column order when it gives several.
  def test_an_inner_fact_giving_a_taken_column_names_that_column
    rules = <<~DL
      relation item(name: symbol).
      relation part(item: item, name: symbol, title: string) lone per (item, name), in item(item).
      relation note(item: item, part: symbol, text: string) in part(item, part).
      item(name: :m).
      part(item: :m, name: :p, title: "P") {
        note(text: "x", part: :p, item: :m).
      }
    DL
    error = assert_raises(Strata::ProgramError) { Strata.program(text: rules) }
    assert_equal "(text):6:3: an inner fact of note takes item from its block", error.message
    error = assert_raises(Strata::ProgramError) { Strata.program(text: rules.sub(", item: :m", "")) }
    assert_equal "(text):6:3: an inner fact of note takes part from its block", error.message
    # Column order, not the parent clause's: sheet comes first in mark.
    cells = <<~DL
      relation cell(row: symbol, col: symbol, sheet: symbol, color: symbol) lone per (row, col, sheet).
      relation mark(sheet: symbol, row: symbol, col: symbol, tag: symbol) in cell(row, col, sheet).
      cell(row: :r, col: :c, sheet: :s, color: :red) {
        mark(row: :r, sheet: :s, tag: :bold).
      }
    DL
    error = assert_raises(Strata::ProgramError) { Strata.program(text: cells) }
    assert_equal "(text):4:3: an inner fact of mark takes sheet from its block", error.message
  end

  # A parser that raises at the 33rd nested block instead of recording
  # the LimitError: the seeded failure of R46's precedence over it.
  class EagerParser < Strata::Parser
    private def limit(at, text) = raise(Strata::LimitError.new(text, at:))
  end

  def test_the_nesting_cases_catch_a_parser_that_raises_at_the_limit
    kase = CASES.find { _1.title == "a parse error inside the 33rd nested block wins over the limit error" }
    source = Strata::Source.from_text(kase.rules, name: "(text)")
    assert_raises(Strata::ParseError) { Strata::Parser.parse([source], role: :rules) }
    assert_raises(Strata::LimitError) { EagerParser.parse([source], role: :rules) }
  end

  def test_trees_compare_without_their_locations
    assert_equal Strata.parse("a(x: 1).\n"), Strata.parse("\n\n   a( x:  1 ) .")
    refute_equal Strata.parse("a(x: 1).\n"), Strata.parse("a(x: 0x1).\n")
  end

  # R65, R8: the separator prints as a literal that reads back as itself.
  def test_a_join_separator_holding_a_quote_and_a_backslash_prints_and_reads_back
    text = "relation a(w: string).\nrelation h(s: string).\nh(s:) if s = join(w, \"\\\"\\\\\") { a(w:) }.\n"
    assert_nil round_trip_problem(text)
    rule = Strata.parse(text).last
    assert_equal "\"\\", rule.body.first.separator.value
    assert_equal "h(s: s) if s = join(w, \"\\\"\\\\\") { a(w: w) }.\n", PRINT.call([rule])
  end

  def test_an_aggregate_built_in_ruby_without_a_separator_has_none
    s = Strata::Syntax
    count = s::Aggregate.new(result: s::Var.new(name: :n), kind: :count, of: nil, body: [])
    assert_nil count.separator
  end

  def test_an_aggregate_built_positionally_keeps_its_members_and_has_no_separator
    s = Strata::Syntax
    body = [s::Atom.new(relation: :a, args: [s::Arg.new(column: :w, value: s::Var.new(name: :w))])]
    sum = s::Aggregate.new(s::Var.new(name: :n), :sum, s::Var.new(name: :w), body)
    assert_nil sum.separator
    assert_equal "n = sum(w) { a(w: w) }", sum.to_s
    joined = s::Aggregate.new(s::Var.new(name: :t), :join, s::Var.new(name: :w), body, s::Const.new(value: ", ", base: nil))
    assert_equal "t = join(w, \", \") { a(w: w) }", joined.to_s
  end

  def test_the_printer_parenthesises_a_tree_built_in_ruby
    s = Strata::Syntax
    minus = ->(l, r) { s::Binary.new(op: :-, left: l, right: r) }
    tree = minus.call(s::Var.new(name: :a), minus.call(s::Var.new(name: :b), s::Var.new(name: :c)))
    assert_equal "a - (b - c)", tree.to_s
  end

  def test_a_refused_column_name_builds_no_class
    with_gc_off do
      before = Data.subclasses.size
      error = assert_raises(Strata::ProgramError) do
        Strata.program(text: "relation ok(x: integer).\nrelation r(id: symbol, hash: integer).\n")
      end
      assert_match(/hash/, error.message)
      assert_equal before, Data.subclasses.size
    end
  end

  # R30, R62: the message names the constant as written, and the
  # interval or the domain it lies outside.
  def test_a_refused_constant_names_itself_and_what_it_lies_outside
    interval = assert_raises(Strata::ProgramError) do
      Strata.program(text: "relation r(w: 1..8).\nforbid f if r(w:), w != 0x10.\n")
    end
    assert_equal "(text):2:1: 0x10 is outside 1..8, the interval of column w of r", interval.message
    known = assert_raises(Strata::ProgramError) do
      Strata.program(text: "relation k(n: symbol).\nrelation r(k: k).\nk(n: :leaf).\nforbid f if r(k: :lef).\n")
    end
    assert_equal "(text):4:1: :lef is not a known value of domain k, for column k of r",
                 known.message
  end

  def test_a_declaration_refused_after_its_columns_builds_no_class
    with_gc_off do
      before = Data.subclasses.size
      assert_raises(Strata::ProgramError) do
        Strata.program(text: "relation ok(x: integer).\nrelation r(id: symbol) lone per nothing.\n")
      end
      assert_equal before, Data.subclasses.size
    end
  end

  def test_nodes_come_after_the_nodes_they_depend_on
    program = Strata.program(text: <<~'DL')
      relation d(x: integer).
      relation a(x: integer).
      relation b(x: integer).
      relation c(x: integer).
      d(x:) if a(x:), a(x:).
      a(x:) if b(x:), b(x:).
      b(x:) if a(x:), c(x:).
    DL
    assert_equal [%i[c], %i[a b], %i[d]], program.nodes.map { _1.relations.sort }
  end

  def test_a_quote_in_a_comment_after_a_string_joins_nothing
    text = "relation r(a: string, b: integer).\nr(a: \"y\" # the \"b\" column\n  , b: 2).\n"
    fact = Strata.parse(text).last
    assert_equal ["y", 2], fact.atom.args.map { _1.value.value }
    assert_equal ["xy"], Strata.parse("r(a: \"x\" # \"\n \"y\").\n").map { _1.atom.args.first.value.value }
  end

  def test_a_string_open_at_the_end_of_the_source_is_a_parse_error
    error = assert_raises(Strata::ParseError) { Strata.parse("r(a: \"abc") }
    assert_equal [1, 6], [error.location.line, error.location.column]
  end

  def test_an_error_message_quoting_much_source_is_cut
    args = (["\"x\""] * 1000).join(", ")
    error = assert_raises(Strata::ProgramError) do
      Strata.program(text: "relation s(x: integer).\nforbid f if s(x:), x = cat(#{args}).\n")
    end
    assert_operator error.message.size, :<, 300
  end

  def test_a_valid_program_builds_one_row_class_per_relation
    with_gc_off do
      before = Data.subclasses.size
      program = Strata.program(text: "relation a(x: integer).\nrelation b(y: a, z: string).\n")
      assert_equal before + 2, Data.subclasses.size
      assert_equal %i[y z], program[:b].row.members
    end
  end

  def test_column_names_refused_and_accepted_by_their_definer
    %w[class hash with to_h then inspect freeze initialize initialize_copy initializer].each do |name|
      assert_raises(Strata::ProgramError, name) { Strata.program(text: "relation r(#{name}: integer).\n") }
    end
    # json defines to_json in a library file, so it is a column like any other.
    assert_respond_to Object.new, :to_json
    %w[to_json relation width].each { Strata.program(text: "relation r(#{_1}: integer).\n") }
  end

  def test_hostile_nesting_raises_a_limit_error_not_a_stack_error
    head = "relation s(x: integer).\nforbid f if s(x: y), y = "
    ["(" * 30_000 + "1" + ")" * 30_000, "-" * 30_000 + "1",
     "1" + " + 1" * 30_000, "band(" * 30_000 + "1" + ", 1)" * 30_000].each do |expression|
      assert_raises(Strata::LimitError) { Strata.program(text: "#{head}#{expression}.\n") }
    end
  end

  def test_a_parse_error_past_too_deep_nesting_still_wins
    head = "relation s(x: integer).\nforbid f if s(x: y), y = "
    ["(" * 30_000 + "1 +" + ")" * 30_000, "(" * 30_000 + "1" + ")" * 29_999,
     "f(" * 30_000 + "1" + ",)" * 30_000].each do |expression|
      assert_raises(Strata::ParseError) { Strata.program(text: "#{head}#{expression}.\n") }
    end
  end

  def test_hostile_sizes_raise_strata_errors
    long_body = "relation a(x: integer).\nforbid f if #{(['a(x: 1)'] * 30_000).join(', ')}.\n"
    assert_raises(Strata::LimitError) { Strata.program(text: long_body) }
    assert_raises(Strata::ParseError) { Strata.program(text: "relation a(x: 0..#{'9' * 1_000_000}).\n") }
    assert_raises(Strata::LimitError) { Strata.program(text: "relation a(x: string).\na(x: #{'"xxxx" ' * 20_000}).\n") }
    assert_raises(Strata::SourceError) { Strata.program(text: " " * 16_777_217) }
  end

  # Each chain is declared from its far end, so the first relation reached
  # leads through every other one before anything is known about it.
  def test_long_chains_of_relations_build_without_recursion
    n = 20_000
    domains = (1...n).reverse_each.map { "relation r#{_1}(x: r#{_1 - 1})." }.join("\n")
    program = Strata.program(text: "#{domains}\nrelation r0(x: integer).\n")
    assert_equal :integer, program[:"r#{n - 1}"].columns.first.base
    decls = (0...n).reverse_each.map { "relation d#{_1}(x: integer)." }.join("\n")
    rules = (1...n).map { "d#{_1}(x:) if d#{_1 - 1}(x:), d#{_1 - 1}(x:)." }.join("\n")
    assert_equal n, Strata.program(text: "#{decls}\n#{rules}\n").nodes.size
    cycle = "#{rules}\nd0(x:) if d#{n - 1}(x:), d#{n - 1}(x:).\n"
    assert_equal [n], Strata.program(text: "#{decls}\n#{cycle}").nodes.map { _1.relations.size }
    domain_cycle = "relation c0(x: c#{n - 1}).\n" + (1...n).map { "relation c#{_1}(x: c#{_1 - 1})." }.join("\n")
    assert_raises(Strata::ProgramError) { Strata.program(text: domain_cycle) }
  end

  def test_a_program_is_immutable_all_through
    program = Strata.program(text: "relation a(x: integer) lone.\na(x: 1).\nforbid f if a(x:), x > 1, n = count { a(x: y) }.\n")
    relation = program[:a]
    checked = program.constraints.first
    statement = checked.statement
    [program.relations, program.facts, program.rules_stated, *program.rules_stated.keys, program.nodes, relation.columns, relation.clauses, relation.by_name,
     statement.body, statement.body.first.args, statement.body.last.body, program.facts.first.values,
     checked.types, *checked.types.keys, Strata.parse("a(x: 1).\n").first.atom.args].each { assert_predicate _1, :frozen? }
  end

  def test_error_messages_are_printable_ascii_with_their_location
    error = assert_raises(Strata::ParseError) { Strata.program(text: "relation a(x: integer).\n\u00e9\e") }
    assert_equal "(text):2:1: character \"\\xC3\\xA9\" starts no token", error.message
    assert error.message.bytes.all? { (0x20..0x7E).cover?(_1) }
  end

  def test_a_program_names_its_text_sources_in_errors_and_defaults_to_text
    text = "relation a(x: integer).\n\u00e9"
    named = assert_raises(Strata::ParseError) { Strata.program(text:, name: "rules/a.dl") }
    assert_equal "rules/a.dl:2:1: character \"\\xC3\\xA9\" starts no token", named.message
    assert_equal "rules/a.dl", named.location.file
    two = Strata.program(text: ["relation a(x: integer).", "a(x: 1)."], name: %w[rules/a.dl b.dl])
    assert_equal %w[rules/a.dl b.dl], two.sources
    assert_equal ["(text)"], Strata.program(text: "relation a(x: integer).").sources
    checked = assert_raises(Strata::ProgramError) { Strata.program(text: "relation a(x: integer).\na(y: 1).", name: "c.dl") }
    assert_match(/\Ac\.dl:2:1: /, checked.message)
  end

  def test_a_name_is_a_string_or_a_list_of_strings
    rules = "relation a(x: integer)."
    [nil, 7, :sym, [nil], ["a.dl", 1]].each do |bad|
      error = assert_raises(Strata::ValueError, bad.inspect) { Strata.program(text: rules, name: bad) }
      assert_equal bad.inspect, error.value.inspect
    end
    assert_raises(Strata::ValueError) { Strata.parse(rules, name: nil) }
    assert_raises(Strata::ValueError) { Strata.parse(rules, name: %w[a.dl]) }
  end

  def test_a_list_of_names_as_long_as_the_texts_is_required
    rules = ["relation a(x: integer).", "a(x: 1)."]
    few = assert_raises(Strata::ValueError) { Strata.program(text: rules, name: %w[a.dl]) }
    assert_equal "1 name for 2 texts", few.message
    many = assert_raises(Strata::ValueError) { Strata.program(text: rules.first, name: %w[a.dl b.dl]) }
    assert_equal "2 names for 1 text", many.message
  end

  def test_a_name_with_control_characters_is_escaped_in_an_error
    error = assert_raises(Strata::ParseError) { Strata.program(text: "relation a(x: integer).\n\u00e9", name: "r\e]0;x\u00e9\n.dl") }
    assert error.message.bytes.all? { (0x20..0x7E).cover?(_1) }
    assert_match(/\Ar\\x1B\]0;x\\xC3\\xA9\\x0A\.dl:2:1: /, error.message)
    assert_equal "r\e]0;x\u00e9\n.dl", error.location.file
  end

  def test_files_and_named_text_number_and_name_sources_together
    Dir.mktmpdir do |dir|
      path = File.join(dir, "decls.dl")
      File.write(path, "relation a(x: integer).\n")
      program = Strata.program(files: [path], text: ["a(x: 1).", "a(x: 2)."], name: %w[one.dl two.dl])
      assert_equal [path, "one.dl", "two.dl"], program.sources
      error = assert_raises(Strata::ProgramError) { Strata.program(files: [path], text: ["a(x: 1).", "a(y: 2)."], name: %w[one.dl two.dl]) }
      assert_match(/\Atwo\.dl:1:1: /, error.message)
      assert_equal 2, error.location.source
    end
  end

  def test_a_name_changed_after_the_call_does_not_change_the_program
    name = +"rules.dl"
    program = Strata.program(text: "relation a(x: integer).", name:)
    list = [+"a.dl"]
    other = Strata.program(text: "relation a(x: integer).", name: list)
    name << "-changed"
    list.first << "-changed"
    assert_equal ["rules.dl"], program.sources
    assert_equal ["a.dl"], other.sources
    assert program.sources.all?(&:frozen?)
  end

  def test_a_source_error_names_the_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.dl")
      File.binwrite(path, "relation a(x: integer).\n\0")
      error = assert_raises(Strata::SourceError) { Strata.program(files: [path]) }
      assert_equal [path, 2, 1], [error.location.file, error.location.line, error.location.column]
      missing = assert_raises(Strata::SourceError) { Strata.program(files: [File.join(dir, "none.dl")]) }
      assert_match(/none\.dl/, missing.message)
    end
  end

  def test_a_facts_source_holds_only_facts_and_blocks
    assert_equal 2, Strata.parse("a(x: 1).\nb(x: 2) { c(y: 3). }\n", role: :facts).size
    ["relation b(y: integer).\n", "a(x: 1) if b(x: 1).\n", "forbid f if a(x: 1).\n"].each do |text|
      assert_raises(Strata::ParseError, text) { Strata.parse(text, role: :facts) }
    end
  end

  def test_a_file_name_prints_escaped_whatever_its_bytes_or_class
    at = Strata::Location.new(file: "d\xFF.dl".b, line: 1, column: 2)
    assert_equal "d\\xFF.dl:1:2", at.to_s
    assert_equal "d\\xFF.dl:1:2: found \\xC3\\xA9", Strata::ParseError.new("found \u00E9", at:).message
    assert_equal "d\\xFF.dl: \\xC3\\xA9", Strata::SourceError.new("\u00E9", file: "d\xFF.dl".b).message
    missing = Pathname.new(File.join(Dir.tmpdir, "strata-missing-#{Process.pid}.dl"))
    error = assert_raises(Strata::SourceError) { Strata.program(files: [missing]) }
    assert_equal "#{missing}: cannot be read (ENOENT)", error.message
    assert_equal "#{missing}:1:1", Strata::Location.new(file: missing, line: 1, column: 1).to_s
  end

  def test_an_unknown_role_is_refused
    error = assert_raises(Strata::ValueError) { Strata.parse("a(x: 1).", role: :bogus) }
    assert_equal :bogus, error.value
  end

  def test_the_library_requires_only_the_standard_library
    files = [File.join(LIB, "strata.rb"), *Dir[File.join(LIB, "strata", "**", "*.rb")]]
    assert_operator files.size, :>, 2
    files.each do |file|
      File.read(file).scan(/\b(require|require_relative|autoload)\b\s*\(?\s*(?::\w+\s*,\s*)?["']([^"']+)["']/).each do |kind, path|
        inside = kind == "require_relative" && File.expand_path(path, File.dirname(file)).start_with?(File.join(LIB, ""))
        assert(kind == "require_relative" ? inside : STDLIB.include?(path), "#{file}: #{kind} #{path}")
      end
    end
    script = "seen = $LOADED_FEATURES.dup; require #{File.join(LIB, 'strata').inspect}; puts $LOADED_FEATURES - seen"
    loaded = IO.popen([RbConfig.ruby, "--disable-gems", "-e", script], &:read).lines(chomp: true)
    assert_predicate $?, :success?
    roots = [LIB, RbConfig::CONFIG["rubylibdir"], RbConfig::CONFIG["rubyarchdir"]].map { File.join(_1, "") }
    assert_includes loaded, File.join(LIB, "strata.rb")
    loaded.each { |path| assert(roots.any? { path.start_with?(_1) }, path) }
  end

  private

  def with_gc_off
    GC.disable
    yield
  ensure
    GC.enable
  end
end
