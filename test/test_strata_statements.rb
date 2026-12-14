# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Programs from Ruby values (docs/design.md section 5.7; LANGUAGE.md R51):
# Syntax nodes built in Ruby and given as statements: build the program
# their printed text builds, as one more rules source named
# (statements); a node that prints to text of another meaning, or holds
# a value that is not a Strata value, is refused. Expectations are
# written from the reference.

require "minitest/autorun"
require_relative "../lib/strata"

class StrataStatementsTest < Minitest::Test
  S = Strata::Syntax

  TEXT = <<~DL
    relation edge(a: integer, b: integer).
    relation path(a: integer, b: integer).
    edge(a: 1, b: 2).
    edge(a: 2, b: 3).
    path(a:, b:) if edge(a:, b:).
    path(a:, b:) if path(a:, b: c), edge(a: c, b:).
    forbid looped if path(a:, b: a).
  DL

  def var(name) = S::Var.new(name:)
  def const(value, base = nil) = S::Const.new(value:, base:)
  def arg(column, value) = S::Arg.new(column:, value:)
  def atom(relation, **args) = S::Atom.new(relation:, args: args.map { arg(_1, _2) })
  def declaration(name, **columns) =
    S::Declaration.new(name:, columns: columns.map { S::ColumnDeclaration.new(name: _1, type: _2) }, clauses: [])
  def integer = S::TypeName.new(name: :integer)
  def fact(relation, **args) = S::Fact.new(atom: atom(relation, **args.transform_values { const(_1) }))

  def built
    [declaration(:edge, a: integer, b: integer), declaration(:path, a: integer, b: integer),
     fact(:edge, a: 1, b: 2), fact(:edge, a: 2, b: 3),
     S::Rule.new(head: atom(:path, a: var(:a), b: var(:b)), body: [atom(:edge, a: var(:a), b: var(:b))]),
     S::Rule.new(head: atom(:path, a: var(:a), b: var(:b)),
                 body: [atom(:path, a: var(:a), b: var(:c)), atom(:edge, a: var(:c), b: var(:b))]),
     S::Forbid.new(label: :looped, body: [atom(:path, a: var(:a), b: var(:a))])]
  end

  def model_rows(program, relation) = program.database.check!.rows(relation).map(&:to_h)

  def test_statements_built_in_ruby_build_the_program_their_text_builds
    from_text = Strata.program(text: TEXT)
    from_nodes = Strata.program(statements: built)
    %i[edge path].each { assert_equal model_rows(from_text, _1), model_rows(from_nodes, _1) }
    assert_equal [{ a: 1, b: 2 }, { a: 1, b: 3 }, { a: 2, b: 3 }], model_rows(from_nodes, :path)
  end

  def test_statements_the_parser_built_give_the_same_program
    program = Strata.program(statements: Strata.parse(TEXT))
    assert_equal model_rows(Strata.program(text: TEXT), :path), model_rows(program, :path)
  end

  def test_statements_follow_files_and_text_as_one_source_named_statements
    program = Strata.program(text: "relation a(x: integer).\na(x: 1).\n", statements: [fact(:a, x: 1)])
    assert_equal ["(text)", "(statements)"], program.sources
    restated = program.database.check.findings.first
    assert_instance_of Strata::Restated, restated
    assert_equal ["(statements)", 1, 1], [restated.location.file, restated.location.line, restated.location.column]
  end

  def test_an_error_in_a_statement_is_located_in_the_printed_statements
    error = assert_raises(Strata::ProgramError) { Strata.program(statements: [declaration(:a, x: integer), fact(:b, x: 1)]) }
    assert_equal ["(statements)", 2, 1], [error.location.file, error.location.line, error.location.column]
  end

  # The printer adds the parentheses the nesting needs (R33):
  # (x + 1) * 2, not x + 1 * 2.
  def test_an_expression_built_without_parentheses_keeps_its_nesting
    sum = S::Binary.new(op: :+, left: var(:x), right: const(1))
    rule = S::Rule.new(head: atom(:b, y: var(:y)),
                       body: [atom(:a, x: var(:x)), S::Comparison.new(op: :"=", left: var(:y), right: S::Binary.new(op: :*, left: sum, right: const(2)))])
    program = Strata.program(statements: [declaration(:a, x: integer), declaration(:b, y: integer), fact(:a, x: 4), rule])
    assert_equal [{ y: 10 }], model_rows(program, :b)
  end

  def test_a_negative_constant_built_in_ruby_reads_as_the_negative_number
    rule = S::Rule.new(head: atom(:b, y: var(:y)),
                       body: [atom(:a, x: var(:x)), S::Comparison.new(op: :"=", left: var(:y), right: S::Binary.new(op: :+, left: var(:x), right: const(-5)))])
    negated = S::Fact.new(atom: atom(:a, x: S::Neg.new(operand: const(7))))
    program = Strata.program(statements: [declaration(:a, x: integer), declaration(:b, y: integer), fact(:a, x: 4), negated, rule])
    assert_equal [{ y: -12 }, { y: -1 }], model_rows(program, :b)
  end

  def test_a_constant_that_is_not_a_strata_value_is_a_value_error
    [1.5, nil, 2**64, "a\u0000b", :"Not a name"].each do |value|
      assert_raises(Strata::ValueError, value.inspect) { Strata.program(statements: [declaration(:a, x: integer), fact(:a, x: value)]) }
    end
  end

  # A name holding text of its own prints to other statements; it is
  # refused, not read as what it spells.
  def test_a_statement_printing_to_text_of_another_meaning_is_refused
    smuggled = S::Fact.new(atom: atom(:"a(x: 1).\na", x: const(2)))
    error = assert_raises(Strata::ProgramError) { Strata.program(statements: [declaration(:a, x: integer), smuggled]) }
    assert_match(/statement 2 of statements: prints to text of another meaning/, error.message)
    assert_raises(Strata::ProgramError) { Strata.program(statements: [declaration(:a, x: S::TypeName.new(name: "integer"))]) }
  end

  # Every source is read before any is printed or parsed (R46's stages).
  def test_a_source_error_comes_before_a_statement_that_does_not_print
    assert_raises(Strata::SourceError) do
      Strata.program(files: [File.join(__dir__, "no-such-file.dl")], statements: [fact(:a, x: 1.5)])
    end
  end

  def test_anything_but_a_statement_node_is_refused
    [["relation a(x: integer)."], [atom(:a, x: const(1))], [S::Query.new(body: [atom(:a, x: var(:x))])], [nil], [false],
     [declaration(:a, x: integer), nil]].each do |statements|
      error = assert_raises(Strata::ProgramError) { Strata.program(statements:) }
      assert_match(/not a statement/, error.message)
    end
  end

  def block(head, *facts) = S::Block.new(head:, facts:)

  # A chain of blocks built by a loop, each head c(**args) holding the
  # block before it: the chain is depth blocks deep.
  def chain(depth, **args)
    head = atom(:c, **args.transform_values { const(_1) })
    (1...depth).reduce(block(head)) { |inner, _| block(head, inner) }
  end

  # The recursive printer the loop of Syntax.print replaces: a seeded
  # failure of the deep-chain test.
  def recursive_text(node) =
    node.is_a?(S::Block) ? "#{node.head} {\n#{node.facts.map { "  #{recursive_text(_1)}\n" }.join}}" : "#{node}."

  def test_a_nested_block_built_in_ruby_prints_to_text_parsing_back_to_it
    nested = block(atom(:item, name: const(:manual)),
                   block(atom(:part, name: const(:setup), title: const("Setup")), atom(:note, text: const("Read."))),
                   atom(:part, name: const(:use), title: const("Use")))
    text = Strata::Statements.source([nested]).text
    assert_equal <<~DL, text
      item(name: :manual) {
        part(name: :setup, title: "Setup") {
          note(text: "Read.").
        }
        part(name: :use, title: "Use").
      }
    DL
    assert_equal [nested], Strata.parse(text)
    assert_equal text, "#{nested}\n"
  end

  # R59, R51: a chain far deeper than the Ruby stack prints by the loop
  # to text under R1's size, whose 33rd head the parser refuses where it
  # stands in (statements); nothing recurses on the way.
  def test_a_ten_thousand_deep_chain_built_in_ruby_is_a_located_limit_error
    deep = chain(10_000, n: 1)
    text = Strata::Statements.source([deep]).text
    assert_equal "#{deep}\n", text
    assert_operator text.bytesize, :<, 2 * 1024 * 1024
    error = assert_raises(Strata::LimitError) { Strata.program(statements: [deep]) }
    assert_equal ["(statements)", 33, 65], [error.location.file, error.location.line, error.location.column]
    assert_raises(SystemStackError) { recursive_text(deep) }
  end

  # The cap is what keeps that text small. The seeded failure of the
  # deep-chain test, a printer indenting two more spaces at every level,
  # is computed rather than run, to spare the test 200 MB: it would write
  # the same lines, each line n of the 20,000 at depth min(n, 19,999 - n)
  # holding 2 * depth - 64 more spaces past the cap, and its text would
  # fail R1 with a SourceError instead of giving the LimitError.
  def test_indentation_capped_at_the_depth_limit_keeps_the_deep_chain_text_linear
    capped = S.print([chain(10_000, n: 1)])
    assert_equal "#{' ' * 64}c(n: 1) {\n", capped.lines[40]
    assert_equal capped.lines[40], capped.lines[9_000]
    extra = (0...20_000).sum { [(2 * [_1, 19_999 - _1].min) - 64, 0].max }
    assert_operator capped.bytesize + extra, :>, 16_777_216 * 10
  end

  # R46: R1's size is checked on the printed text before the parser sees
  # its 33rd head.
  def test_a_deep_chain_printing_past_the_size_limit_is_a_source_error_first
    long = chain(300, s: "a" * 65_536)
    error = assert_raises(Strata::SourceError) { Strata.program(statements: [long]) }
    assert_match(/\(statements\)/, error.message)
  end

  # Names holding text of their own can hide a deep chain's braces in a
  # folded text block (R8) that the parser accepts; the chain is then
  # refused as text of another meaning, never compared by recursion.
  def test_a_deep_chain_hidden_in_a_text_block_by_its_names_is_refused_without_recursion
    inner = S::Atom.new(relation: :c, args: [])
    top = S::Atom.new(relation: :"t(s: \"\"\">\n", args: [])
    hidden = block(top, (1...8_000).reduce(block(inner)) { |chain, _| block(inner, chain) })
    closer = S::Fact.new(atom: S::Atom.new(relation: :"\"\"\").\nu", args: []))
    assert_equal 2, Strata.parse(Strata::Statements.source([hidden, closer]).text).size
    error = assert_raises(Strata::ProgramError) { Strata.program(statements: [hidden, closer]) }
    assert_match(/statement 1 of statements: prints to text of another meaning/, error.message)
  end

  def test_a_block_holding_anything_but_atoms_and_blocks_is_refused
    rule = S::Rule.new(head: atom(:a, x: var(:x)), body: [atom(:b, x: var(:x))])
    error = assert_raises(Strata::ProgramError) { Strata.program(statements: [block(atom(:a, x: const(1)), rule)]) }
    assert_match(/a block holds atoms and blocks, not a Strata::Syntax::Rule/, error.message)
  end

  def test_an_unknown_arithmetic_operator_is_refused
    bad = S::Binary.new(op: :^, left: S::Binary.new(op: :+, left: var(:x), right: const(1)), right: const(2))
    rule = S::Rule.new(head: atom(:b, y: var(:y)),
                       body: [atom(:a, x: var(:x)), S::Comparison.new(op: :"=", left: var(:y), right: bad)])
    assert_raises(Strata::ProgramError) { Strata.program(statements: [declaration(:a, x: integer), declaration(:b, y: integer), rule]) }
  end
end
