# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# The README's examples, run. The README is one tour whose blocks build on
# each other, so its ruby blocks run in order in one binding. The README's
# conventions, all checked here:
#
# * Every fence is a ruby, sh or text block, so a misspelt fence fails.
# * A line of a ruby block ending in `# => VALUE` is an assertion: the
#   expression before the comment must equal VALUE, itself evaluated. Every
#   assertion must run, so one inside a `rescue` fails when nothing raises.
# * A ruby block that starts with `# Gemfile` is a Gemfile, not run.
# * A text block after a ruby block is what that block prints.
# * A sh block holds only `strata` command lines, each run through
#   Strata::CLI.run (not as a subprocess) in a directory holding the
#   tour's `rules.dl` and `facts.dl`, and each must exit 0; the text block
#   after it is their standard output, one after another.

require "minitest/autorun"
require "shellwords"
require "stringio"
require "tmpdir"
require_relative "../lib/strata"
require_relative "../lib/strata/cli"

class ReadmeTest < Minitest::Test
  README = File.expand_path("../README.md", __dir__)
  LANGUAGES = %w[ruby sh text].freeze
  ASSERTION = /^([ \t]*)(\S.*?)[ \t]+#[ \t]*=>[ \t]+(.+)$/

  # A fenced block: its language, its text and the line its text starts on.
  Block = Data.define(:language, :text, :line)

  # The fenced blocks of README.md, in order.
  def self.blocks(text)
    text.to_enum(:scan, /^```(\w*)\n(.*?)^```$/m).map do
      match = Regexp.last_match
      Block.new(language: match[1], text: match[2], line: text[0...match.begin(2)].count("\n") + 1)
    end
  end

  # A binding with no locals of the test, for the README's code to define its own.
  def self.fresh_binding = binding

  def test_the_readme_examples_run_and_print_what_the_readme_says
    text = File.read(README)
    blocks = self.class.blocks(text)
    assert_equal text.scan(/^[ \t]*```/).size, blocks.size * 2, "a fence of README.md pairs with no other"
    assert_equal [], blocks.map(&:language) - LANGUAGES, "a fence of README.md has another language"

    context = self.class.fresh_binding
    asserted = run_ruby_blocks(blocks, context)
    run_shell_blocks(blocks, files: { "rules.dl" => context.local_variable_get(:rules),
                                      "facts.dl" => context.local_variable_get(:facts) })
    refute_empty asserted
  end

  private

  # Runs the ruby blocks in the binding, checking what they print, and
  # returns the ids of the assertions that ran; all of them must.
  def run_ruby_blocks(blocks, context)
    planned = []
    executed = []
    context.local_variable_set(:__check, lambda { |actual, expected, id|
      executed << id
      assert expected == actual, "expected #{expected.inspect}, got #{actual.inspect}"
    })

    blocks.each_with_index do |block, index|
      next unless block.language == "ruby" && !block.text.start_with?("# Gemfile")

      code = block.text.gsub(ASSERTION) do
        planned << planned.size
        "#{Regexp.last_match(1)}__check.(#{Regexp.last_match(2)}, #{Regexp.last_match(3)}, #{planned.last})"
      end
      printed, = capture_io { context.eval(code, "README.md", block.line) }
      assert_equal expected_output(blocks, index).to_s, printed, "output of the ruby block at README.md:#{block.line}"
    end

    assert_equal planned, executed.sort, "every # => assertion of README.md runs"
    planned
  end

  def run_shell_blocks(blocks, files:)
    Dir.mktmpdir("strata-readme") do |dir|
      files.each { |name, text| File.write(File.join(dir, name), text) }

      shells = blocks.each_index.select { blocks[_1].language == "sh" }
      shells.each do |index|
        commands = blocks[index].text.lines.map(&:strip).reject { _1.empty? || _1.start_with?("#") }
        out = Dir.chdir(dir) { commands.sum("") { run_command(_1) } }
        assert_equal expected_output(blocks, index), out, "output of the sh block at README.md:#{blocks[index].line}"
      end
    end
  end

  # The text of the block after a ruby or sh block, if it is a text block.
  def expected_output(blocks, index) = blocks[index + 1]&.then { _1.text if _1.language == "text" }

  # The standard output of one `strata` command line, which must exit 0.
  def run_command(line)
    assert line.start_with?("strata "), "a sh block line of README.md is no strata command: #{line}"
    stdout = StringIO.new
    status = Strata::CLI.run(line.shellsplit.drop(1), stdout:, stderr: StringIO.new)
    assert_equal 0, status, line
    stdout.string
  end
end
