# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# What a check counted (docs/design.md section 5.5): report.stats. The
# expected counts are worked out by hand from R60's counting rules, one
# step for each candidate row a positive atom examines and one row for
# each row a rule derives that its relation does not hold yet, with the
# atoms of a body joined in the planner's order: next the atom with the
# most columns bound by constants or earlier atoms, ties in text order.

require "minitest/autorun"
require_relative "../lib/strata"

class StrataStatsTest < Minitest::Test
  # Nodes e, p, q, s and t, each a relation of its own, in that order:
  # e and s read nothing, p and q read e, t reads s.
  RULES = <<~DL
    relation e(a: integer, b: 0..9).
    relation p(a: integer, b: integer).
    relation q(a: integer).
    relation s(a: integer).
    relation t(a: integer).
    p(a:, b:) if e(a:, b:).
    q(a:) if e(a:, b:), e(a: b).
    t(a:) if s(a:).
    forbid big if p(a:, b:), b > 5.
  DL

  FACTS = "e(a: 1, b: 2).\ne(a: 2, b: 3).\ne(a: 3, b: 3).\ns(a: 7).\n"

  def program = @program ||= Strata.program(text: RULES)

  def node(relations, rows, steps, status = :evaluated) =
    Strata::Stats::Node.new(relations:, rows:, steps:, status:)

  def constraint(label, steps, status = :evaluated) = Strata::Stats::Constraint.new(label:, steps:, status:)

  # p examines the three rows of e and derives three rows. q's first atom
  # examines the three rows of e; its second, with a bound to b, examines
  # the one row of e whose a is 2, 3 and 3 in turn: six steps, and the
  # rows 1, 2 and 3. t examines s(a: 7) and derives it. big examines the
  # three rows of p.
  def test_a_report_counts_the_stated_rows_and_each_nodes_rows_and_steps
    stats = program.database(text: FACTS).check.stats
    assert_equal [node(%i[e], 0, 0), node(%i[p], 3, 3), node(%i[q], 3, 6), node(%i[s], 0, 0), node(%i[t], 1, 1)],
                 stats.nodes
    assert_equal [constraint(:big, 3)], stats.constraints
    assert_equal [4, 7, 13], [stats.stated, stats.rows, stats.steps]
  end

  def test_a_restated_row_counts_once_and_what_reads_its_relation_is_skipped
    stats = program.database(text: "#{FACTS}e(a: 1, b: 2).\n").check.stats
    assert_equal [node(%i[e], 0, 0), node(%i[p], 0, 0, :skipped), node(%i[q], 0, 0, :skipped), node(%i[s], 0, 0),
                  node(%i[t], 1, 1)], stats.nodes
    assert_equal [constraint(:big, 0, :skipped)], stats.constraints
    assert_equal [4, 1, 1], [stats.stated, stats.rows, stats.steps]
  end

  # R50: Stats has one entry for each constraint statement, so a shared
  # label shows which of its constraints were skipped; Report#skipped
  # lists the label once.
  SHARED = "relation a(x: 0..9).\nrelation b(x: integer).\nforbid f if a(x:).\nforbid f if b(x:).\n"

  def test_a_shared_label_has_a_stats_entry_for_each_constraint_in_statement_order
    report = Strata.program(text: SHARED).database(text: "a(x: 12).\nb(x: 1).\n").check
    assert_equal [constraint(:f, 0, :skipped), constraint(:f, 1)], report.stats.constraints
    assert_equal %i[f], report.skipped
  end

  def test_a_shared_label_whose_constraints_are_all_skipped_has_each_entry_skipped
    report = Strata.program(text: SHARED.sub("b(x:)", "a(x:), x > 1")).database(text: "a(x: 12).\n").check
    assert_equal [constraint(:f, 0, :skipped), constraint(:f, 0, :skipped)], report.stats.constraints
    assert_equal %i[f], report.skipped
  end

  def test_a_derived_row_already_stated_counts_no_row
    stats = Strata.program(text: "relation s(a: integer).\nrelation t(a: integer).\nt(a: 1).\nt(a:) if s(a:).\n")
                  .database(text: "s(a: 1).\ns(a: 2).\n").check.stats
    assert_equal [node(%i[s], 0, 0), node(%i[t], 1, 2)], stats.nodes
    assert_equal [3, 1, 2], [stats.stated, stats.rows, stats.steps]
  end

  def test_the_statistics_are_frozen
    stats = program.database(text: FACTS).check.stats
    assert_predicate stats, :frozen?
    assert_predicate stats.nodes, :frozen?
    assert_predicate stats.constraints, :frozen?
  end

  # An edit of s reaches s and t only: e, p, q and big give their earlier
  # counts again, marked reused, and the statistics are otherwise those of
  # a fresh database stating the same rows.
  def test_an_edited_database_marks_what_it_reuses_and_otherwise_counts_as_a_fresh_one
    base = program.database(text: FACTS)
    base.check
    edited = base.with(program[:s].row.new(a: 8)).check.stats
    fresh = program.database(text: "#{FACTS}s(a: 8).\n").check.stats
    assert_equal [node(%i[e], 0, 0, :reused), node(%i[p], 3, 3, :reused), node(%i[q], 3, 6, :reused),
                  node(%i[s], 0, 0), node(%i[t], 2, 2)], edited.nodes
    assert_equal [constraint(:big, 3, :reused)], edited.constraints
    assert_equal [5, 8, 14], [edited.stated, edited.rows, edited.steps]
    assert_equal fresh.nodes, edited.nodes.map { _1.with(status: :evaluated) }
    assert_equal fresh.constraints, edited.constraints.map { _1.with(status: :evaluated) }
  end

  def test_a_check_crossing_a_limit_gives_no_statistics
    db = program.database(text: FACTS)
    assert_raises(Strata::LimitError) { db.check(limits: Strata::Limits.new(steps: 12)) }
    assert_equal 13, db.check(limits: Strata::Limits.new(steps: 13)).stats.steps
  end
end
