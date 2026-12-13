# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Random programs over two base relations e0 and e1 and four derived ones:
# p0 and p1 may read each other (one node), p2 and p3 may read each other
# and p0 and p1, and negation and aggregates read only a lower node, so
# every program is stratified. Every variable occurs at least twice.
#
# Column a of a relation may be typed by a relation below it, a domain
# (R13), and a relation below it may be its parent over a or over a and b
# (R63). Besides a parent clause a declaration may carry one clause of R15
# to R18: lone per a, some, or, over a reference's columns, some per a,
# one per a or some per (a, b); so a two-column parent can give
# "some per (a, b), in p0(a, b)". Rules may divide
# by a difference that can be zero (R39), sometimes guarded (R40), in a
# comparison, in a head or inside aggregate braces. So checks give
# Restated, Dangling, Duplicate, Missing, Failure and Violation findings,
# and the nodes that read them are skipped (R50); every column's base
# type is integer, so no row misfits unless a test narrows a column.
class StrataProgramGenerator
  Statement = Data.define(:text, :body) do
    def to_s(literals = body) = literals ? "#{text} if #{literals.join(', ')}." : text
  end

  BASES = %i[e0 e1].freeze
  LOWER = %i[p0 p1].freeze
  UPPER = %i[p2 p3].freeze

  # The values (a, b) a fact may state.
  PAIRS = (0..4).to_a.product((0..4).to_a).freeze

  # The relations that may type column a of each relation, or be its
  # parent: only ones below it, so neither first columns (R13) nor
  # parents (R63) lead back round.
  DOMAINS = { e0: [], e1: %i[e0], p0: BASES, p1: BASES, p2: [*BASES, *LOWER], p3: [*BASES, *LOWER] }.freeze

  # Each derived relation has a side, the base relations its rules may
  # read: one of them, or both.
  def initialize(seed)
    @random = Random.new(seed)
    @sides = [*LOWER, *UPPER].to_h { [_1, chance(0.7) ? [pick(BASES)] : BASES] }.merge(e0: %i[e0], e1: %i[e1])
  end

  # The program's statements, its rules with their body literals as a
  # list, so a test can shuffle both.
  def call = [*declarations, *facts, *[*LOWER, *UPPER].flat_map { rules(_1) }, *constraints]

  private

  def pick(list) = list[@random.rand(list.size)]
  def chance(p) = @random.rand < p

  # A parent, like a domain, is a relation below, over column a or over a
  # and b (R63).
  def declarations =
    DOMAINS.map do |name, below|
      type = below.any? && chance(0.3) ? pick(below) : :integer
      parent = below.any? && chance(0.2) ? pick(below) : nil
      parent_columns = parent ? pick([%w[a], %w[a b]]) : []
      written = [key_clause(name, type, parent_columns), (parent && "in #{parent}(#{parent_columns.join(', ')})")]
      Statement.new(text: "relation #{name}(a: #{type}, b: integer)#{written.compact.map { " #{_1}" }.join(',')}.",
                    body: nil)
    end

  # A clause of R15 to R18 for a declaration, or nil, sometimes. e0 takes
  # none: a finding on it would skip nearly every node. A key of some or
  # one names the columns of a reference (R15): a when column a has a
  # domain or the parent is over a, (a, b) when the parent is over both.
  def key_clause(name, type, parent_columns)
    return nil if name == :e0 || !chance(0.12)

    keys = [*("a" if type != :integer || parent_columns == %w[a]), *("(a, b)" if parent_columns == %w[a b])]
    pick(["lone per a", "some", *keys.map { "some per #{_1}" }, *("one per a" if keys.include?("a"))])
  end

  # Distinct rows of 0..4 by 0..4, one of them sometimes stated again: a
  # Restated row skips every node reading its relation (R50), so it is
  # kept rare. Each base relation states a row with a = 0, the first,
  # which constant relies on.
  def facts =
    BASES.flat_map do |name|
      rows = [[0, @random.rand(5)], *PAIRS.sample(3 + @random.rand(8), random: @random)].uniq
      rows = [*rows, pick(rows)] if chance(0.1)
      rows.map { |a, b| Statement.new(text: "#{name}(a: #{a}, b: #{b}).", body: nil) }
    end

  # A constant compared by = or != with a variable. x fills column a and
  # so may stand for a column typed by a base relation, whose known values
  # (R62) include 0 while a rules source keeps the rows with a = 0; any
  # other variable takes any of 0..4. Order comparisons take any of 0..4
  # (R30 exempts them).
  def constant(variable) = variable == "x" ? 0 : @random.rand(5)

  # A rule reads only relations whose side is within its head's, so an
  # edit of one base relation leaves the nodes on the other side to be
  # reused (docs/design.md section 6.2), unless a domain or a parent joins
  # the sides.
  def rules(head)
    within = ->(names) { names.select { (@sides.fetch(_1) - @sides.fetch(head)).empty? } }
    readable = within.(LOWER.include?(head) ? [*BASES, *LOWER] : [*BASES, *LOWER, *UPPER])
    lower = within.(LOWER.include?(head) ? BASES : [*BASES, *LOWER])
    Array.new(1 + @random.rand(2)) { rule(head, bases: @sides.fetch(head), readable:, lower:) }
  end

  # A head b that divides keeps its magnitude at most y's, so a recursive
  # rule still derives finitely many rows.
  def rule(head, bases:, readable:, lower:)
    return aggregate(head, bases:, lower:) if UPPER.include?(head) && chance(0.2)

    length = 1 + @random.rand(3)
    names = [:x, *Array.new(length - 1) { :"v#{_1}" }, :y]
    atoms = names.each_cons(2).map { |a, b| "#{pick(readable)}(a: #{a}, b: #{b})" }
    b, head_guards = chance(0.08) ? division("y", "x") : ["y", []]
    extras = [*("not #{pick(lower)}(a: x, b: y)" if chance(0.3)),
              *(comparison(pick(%w[x y]), pick(%w[< <= != >=])) if chance(0.3)),
              *("x != y" if chance(0.2)),
              *(chance(0.15) ? compared_division : []),
              *head_guards]
    Statement.new(text: "#{head}(a: x, b: #{b})", body: atoms + extras)
  end

  def comparison(variable, op) = "#{variable} #{op} #{op == '!=' ? constant(variable) : @random.rand(5)}"

  def compared_division
    quotient, guards = division(pick(%w[x y]), pick(%w[x y]))
    ["#{quotient} #{pick(%w[< >= !=])} #{@random.rand(3)}", *guards]
  end

  # dividend / (divisor - k), or mod, which fails when divisor is k
  # (R39), and the literals guarding it (R40): divisor != k, sometimes.
  def division(dividend, divisor)
    k = constant(divisor)
    ["#{dividend} #{pick(%w[/ mod])} (#{divisor} - #{k})", chance(0.5) ? ["#{divisor} != #{k}"] : []]
  end

  # An aggregate over a lower node: it binds n or, when an atom binds n
  # first, tests that n equals its result (R41). Its braces may negate or
  # divide (R43).
  def aggregate(head, bases:, lower:)
    inner = case @random.rand(3)
            in 0 then ["w >= 0"]
            in 1 then ["not #{pick(lower)}(a: w)"]
            in 2 then division("w", "x").then { |quotient, guards| ["#{quotient} >= 0", *guards] }
            end
    braces = ["#{pick(lower)}(a: x, b: w)", *inner].join(", ")
    fold = "n = #{pick(%w[count sum(w) min(w) max(w)])} { #{braces} }"
    outer = chance(0.2) ? "#{pick(bases)}(a: x, b: n)" : "#{pick(bases)}(a: x)"
    Statement.new(text: "#{head}(a: x, b: n)", body: [outer, fold])
  end

  def constraints =
    Array.new(@random.rand(3)) do |index|
      Statement.new(text: "forbid c#{index}", body: ["#{pick([*LOWER, *UPPER])}(a: x, b: y)", *("x = #{constant('x')}" if chance(0.5)), "y > x"])
    end
end
