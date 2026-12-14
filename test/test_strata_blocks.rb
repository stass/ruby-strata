# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# A block abbreviates and never adds information
# (docs/design-labels-blocks-and-text.md sections 1 and 6.6): on random
# trees of nested blocks over parent chains of widths 1 to 3, the nested
# text and the flat text stating each expanded statement once per
# occurrence give the same rows, the same skipped names and the same
# findings, their locations compared through the map from a fact to its
# occurrence ordinal. Its seeded failures: a fill that takes the parent
# clause's columns under any head, and a flat text that writes a
# repeated head once. The generator's seed is printed with every
# failure; STRATA_SEED repeats a run.

require "minitest/autorun"
require_relative "../lib/strata"

class StrataBlocksTest < Minitest::Test
  # b's parent clause names its leading column, c's two columns after its
  # own and d's three after its own; m has no parent. The rule and the
  # constraint give findings located in the rules source.
  RULES = <<~DL
    relation a(id: symbol, v: 0..3) lone per id.
    relation b(id: symbol, n: 0..3, w: 0..3) lone per (id, n), in a(id).
    relation c(z: 0..3, id: symbol, n: 0..3, u: 0..3) lone per (z, id, n), in b(id, n).
    relation d(e: 0..3, z: 0..3, id: symbol, n: 0..3) in c(z, id, n).
    relation m(id: symbol, q: 0..3).
    relation hot(id: symbol, k: 0..1).
    hot(id:, k: w) if b(id:, w:).
    forbid wide if c(u: 3).
  DL
  PROGRAM = Strata.program(text: RULES)
  SEED = Integer(ENV.fetch("STRATA_SEED", Random.new_seed % (2**32)))
  RUNS = 200
  NESTING = 4
  FACTS = "facts"
  COLUMNS = { a: %i[id v], b: %i[id n w], c: %i[z id n u], d: %i[e z id n], m: %i[id q] }.freeze
  # The columns an inner fact takes under a head of its parent, the i-th
  # taking the head's i-th value (R21); under any other head it takes
  # its first column.
  TAKEN = { %i[b a] => %i[id], %i[c b] => %i[id n], %i[d c] => %i[z id n] }.freeze

  # One expanded statement: its relation, its whole row, the columns it
  # takes from its head (none at the top), and its inner facts, nil for
  # a fact that heads no block.
  Node = Data.define(:relation, :row, :taken, :inner)

  # A fill that takes the parent clause's columns whatever the head.
  class WrongFill < Strata::Facts
    private

    def taken_columns(relation, _head) = relation.parent ? relation.parent.columns : [relation.columns.first.name]
  end

  def test_nested_and_flat_texts_give_the_same_model
    problems = trees(RUNS).filter_map { |seed, tree| difference(tree)&.then { "seed #{seed}: #{_1}" } }
    assert_empty problems, "STRATA_SEED=#{SEED}\n#{problems.first(3).join("\n")}"
    split = trees(RUNS).count { |_, tree| split?(tree) }
    assert_operator split, :>=, RUNS / 10, "only #{split} of #{RUNS} trees split a block"
  end

  def test_the_property_catches_a_fill_that_takes_the_parent_columns_under_any_head
    caught = trees(RUNS).count { |_, tree| stated(nested(tree).first, facts: WrongFill) != stated(flat(tree).first) }
    assert_operator caught, :>=, 1, "STRATA_SEED=#{SEED}"
  end

  def test_the_property_catches_a_flat_text_writing_a_repeated_head_once
    caught = trees(RUNS).count { |_, tree| difference(tree, flat: flat(tree, once: true)) }
    assert_operator caught, :>=, 1, "STRATA_SEED=#{SEED}"
  end

  # R59, R64, R51: the limit error of an edit from text names the text.
  def test_an_edit_nesting_33_blocks_is_a_limit_error_located_in_its_text
    database = Strata.program(text: "relation c(n: integer, m: integer).\n").database
    text = "c(n: 0, m: 0) {\n#{(1..32).map { "#{'  ' * _1}c(m: #{_1}) {\n" }.join}#{'}' * 33}\n"
    error = assert_raises(Strata::LimitError) { database.with(text:, name: "more") }
    assert_equal ["more", 33, 65], [error.location.file, error.location.line, error.location.column]
  end

  private

  def trees(count) = Array.new(count) { SEED + _1 }.map { [_1, tree(Random.new(_1))] }

  # nil when the nested text and the flat text agree, else what differs.
  def difference(tree, flat: flat(tree))
    nested_text, nested_lines = nested(tree)
    flat_text, flat_lines = flat
    return "stated rows differ" unless stated(nested_text) == stated(flat_text)

    one = PROGRAM.database(text: nested_text, name: FACTS)
    other = PROGRAM.database(text: flat_text, name: FACTS)
    return "rows differ" unless rows(one) == rows(other)

    one_report = one.check
    other_report = other.check
    return "skipped #{one_report.skipped} and #{other_report.skipped}" unless one_report.skipped == other_report.skipped
    return "finding tallies differ" unless tally(one_report.findings) == tally(other_report.findings)

    mapped = [mapped(one_report.findings, nested_lines), mapped(other_report.findings, flat_lines)]
    return "mapped findings differ: #{mapped.map { _1.first(3) }.inspect[0, 400]}" unless mapped.first == mapped.last

    "derived rows differ" unless one_report.findings.any? || derived(one) == derived(other)
  end

  def derived(database) = database.check!.rows(:hot).map(&:to_h)

  def stated(text, facts: Strata::Facts)
    statings = Strata::FactReader.read([Strata::Source.from_text(text, name: FACTS)])
    facts.new(PROGRAM.relations).call(statings).map { [_1.relation, _1.values] }
  rescue Strata::Error => e
    e.class
  end

  def rows(database) = COLUMNS.keys.to_h { [_1, database.rows(_1).map(&:to_h)] }

  def tally(findings) = findings.map { [_1.class, _1.to_h.except(:location, :first)] }.tally

  # Each finding with a location in the facts text replaced by the
  # ordinal of the expanded statement on that line; a location in the
  # rules source stays as it is.
  def mapped(findings, lines) =
    findings.map { |finding| [finding.class, finding.to_h.transform_values { place(_1, lines) }] }

  def place(value, lines) =
    value.is_a?(Strata::Location) && value.file == FACTS ? [:ordinal, lines.fetch(value.line)] : value

  # A list of top-level statements, now and then a head repeated with
  # other inner facts, which splits its block.
  def tree(random)
    Array.new(random.rand(1..4)).each_with_object([]) do |_, top|
      repeat = top.find(&:inner) if random.rand(4).zero?
      top << (repeat ? repeat.with(inner: inner(random, repeat, 2)) : node(random, COLUMNS.keys.sample(random:), {}, [], 1))
    end
  end

  # A statement of the relation with its taken values, its block holding
  # up to three inner facts, some repeating the one before. The recursion
  # is bounded by NESTING.
  def node(random, relation, given, taken, depth)
    row = COLUMNS.fetch(relation).to_h { |column| [column, given.fetch(column) { value(column, random) }] }
    head = Node.new(relation:, row:, taken:, inner: nil)
    depth == NESTING || random.rand(2).zero? ? head : head.with(inner: inner(random, head, depth + 1))
  end

  def inner(random, head, depth)
    Array.new(random.rand(4)).each_with_object([]) do |_, facts|
      facts << (facts.any? && random.rand(4).zero? ? facts.last : child(random, head, depth))
    end
  end

  def child(random, head, depth)
    relation = COLUMNS.keys.sample(random:)
    taken = TAKEN.fetch([relation, head.relation]) { [COLUMNS.fetch(relation).first] }
    node(random, relation, taken.zip(head.row.values).to_h, taken, depth)
  end

  def value(column, random)
    return %i[x y].sample(random:) if column == :id

    random.rand(30).zero? ? 4 : random.rand(3)
  end

  def split?(tree) = tree.map(&:row).uniq.size < tree.size

  # The nested text and the map from each line holding a fact to the
  # ordinal of its expanded statement.
  def nested(tree)
    lines = []
    ordinals = {}
    walk = lambda do |node, depth|
      ordinals[lines.size + 1] = ordinals.size
      text = atom(node, node.row.except(*node.taken))
      lines << "#{'  ' * depth}#{text}#{node.inner ? ' {' : '.'}"
      next unless node.inner

      node.inner.each { walk.call(_1, depth + 1) }
      lines << "#{'  ' * depth}}"
    end
    tree.each { walk.call(_1, 0) }
    ["#{lines.join("\n")}\n", ordinals]
  end

  # The flat text, each expanded statement a fact on its own line with
  # every column written, in the same order; with once:, a head whose
  # row an earlier head stated is left out.
  def flat(tree, once: false)
    pending = tree.reverse
    facts = []
    heads = {}
    until pending.empty?
      node = pending.pop
      facts << atom(node, node.row) unless once && node.inner && heads.key?(node.row)
      heads[node.row] = true if node.inner
      pending.concat(node.inner.reverse) if node.inner
    end
    ["#{facts.map { "#{_1}." }.join("\n")}\n", (1..facts.size).to_h { [_1, _1 - 1] }]
  end

  def atom(node, columns) = "#{node.relation}(#{columns.map { "#{_1}: #{Strata::Syntax.literal(_2)}" }.join(', ')})"
end
