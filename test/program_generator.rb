# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Random programs over two base relations e0 and e1 and four derived ones:
# p0 and p1 may read each other (one node), p2 and p3 may read each other
# and p0 and p1, and negation and aggregates read only a lower node, so
# every program is stratified. Every variable occurs at least twice.
class StrataProgramGenerator
  Statement = Data.define(:text, :body) do
    def to_s(literals = body) = literals ? "#{text} if #{literals.join(', ')}." : text
  end

  BASES = %i[e0 e1].freeze
  LOWER = %i[p0 p1].freeze
  UPPER = %i[p2 p3].freeze

  def initialize(seed)
    @random = Random.new(seed)
  end

  # The program's statements, its rules with their body literals as a
  # list, so a test can shuffle both.
  def call = [*declarations, *facts, *[*LOWER, *UPPER].flat_map { rules(_1) }, *constraints]

  private

  def pick(list) = list[@random.rand(list.size)]
  def chance(p) = @random.rand < p

  def declarations =
    [*BASES, *LOWER, *UPPER].map do |name|
      clause = name != :e0 && chance(0.15) ? " lone per a" : ""
      Statement.new(text: "relation #{name}(a: integer, b: integer)#{clause}.", body: nil)
    end

  def facts =
    BASES.flat_map do |name|
      Array.new(3 + @random.rand(8)) { Statement.new(text: "#{name}(a: #{@random.rand(5)}, b: #{@random.rand(5)}).", body: nil) }
    end

  def rules(head)
    readable = LOWER.include?(head) ? [*BASES, *LOWER] : [*BASES, *LOWER, *UPPER]
    lower = LOWER.include?(head) ? BASES : [*BASES, *LOWER]
    Array.new(1 + @random.rand(2)) { rule(head, readable, lower) }
  end

  def rule(head, readable, lower)
    return aggregate(head, lower) if UPPER.include?(head) && chance(0.2)

    length = 1 + @random.rand(3)
    names = [:x, *Array.new(length - 1) { :"v#{_1}" }, :y]
    atoms = names.each_cons(2).map { |a, b| "#{pick(readable)}(a: #{a}, b: #{b})" }
    extras = [*("not #{pick(lower)}(a: x, b: y)" if chance(0.3)),
              *("#{pick(%w[x y])} #{pick(%w[< <= != >=])} #{@random.rand(5)}" if chance(0.3)),
              *("x != y" if chance(0.2))]
    Statement.new(text: "#{head}(a: x, b: y)", body: atoms + extras)
  end

  def aggregate(head, lower) =
    Statement.new(text: "#{head}(a: x, b: n)",
                  body: ["#{pick(BASES)}(a: x)", "n = #{pick(%w[count sum(w) max(w)])} { #{pick(lower)}(a: x, b: w), w >= 0 }"])

  def constraints =
    Array.new(@random.rand(3)) do |index|
      Statement.new(text: "forbid c#{index}", body: ["#{pick([*LOWER, *UPPER])}(a: x, b: y)", "x = #{@random.rand(5)}", "y > x"])
    end
end
