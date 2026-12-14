# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# The strata command (docs/design.md section 10.1): what it prints, where,
# and its exit status. The expected lines are written from the design and
# LANGUAGE.md (R53, R58, R61), not from the command's output. Each test
# runs the command in the process; one runs exe/strata itself.

require "minitest/autorun"
require "open3"
require "stringio"
require "tmpdir"
require_relative "../lib/strata/cli"

class StrataCliTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  RULES = <<~'DL'
    relation register(id: symbol, width: 1..64, note: string).
    relation wide(id: symbol).
    wide(id:) if register(id:, width: w), w > 8.
  DL

  FACTS = <<~DL
    register(id: :tv, width: 16, note: "tv").
    register(id: :mouse, width: 16, note: "mouse").
    register(id: :status, width: 8, note: "st\u00E9tus").
  DL

  # What one run gave: its exit status and everything it wrote.
  Run = Data.define(:status, :out, :err)

  def setup
    @dir = Dir.mktmpdir("strata-cli")
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def file(name, text)
    File.join(@dir, name).tap { File.write(_1, text) }
  end

  def strata(*argv)
    out = StringIO.new
    err = StringIO.new
    status = Strata::CLI.run(argv, stdout: out, stderr: err)
    Run.new(status:, out: out.string, err: err.string)
  end

  def rules = file("rules.dl", RULES)
  def facts = file("facts.dl", FACTS)

  def assert_usage_error(run, text)
    assert_equal 2, run.status
    assert_equal "", run.out
    assert_equal "strata: #{text}\n#{Strata::CLI::USAGE}\n", run.err
  end

  # Checking

  def test_a_database_without_findings_prints_nothing_and_exits_zero
    assert_equal Run.new(status: 0, out: "", err: ""), strata(rules, "--facts", facts)
  end

  def test_rules_alone_are_checked
    assert_equal Run.new(status: 0, out: "", err: ""), strata(rules)
  end

  def test_each_finding_is_printed_on_a_line_of_its_own_and_exits_one
    bad = file("bad.dl", "register(id: :a, width: 99, note: \"\").\nregister(id: :b, width: 0, note: \"\").\n")
    expected = "#{bad}:1:1: register(id: :a, width: 99, note: \"\"): width does not fit its type\n" \
               "#{bad}:2:1: register(id: :b, width: 0, note: \"\"): width does not fit its type\n"
    assert_equal Run.new(status: 1, out: expected, err: ""), strata(rules, "-f", facts, "-f", bad)
  end

  def test_rules_files_are_one_program_in_the_order_given
    declare = file("declare.dl", "relation flag(id: symbol).\n")
    use = file("use.dl", "flag(id: :on).\nforbid flagged if flag(id: x).\n")
    assert_equal Run.new(status: 1, out: "#{use}:2:1: constraint flagged holds: x: :on\n", err: ""), strata(declare, use)
  end

  # Errors

  def test_a_source_error_prints_its_located_message_on_stderr_and_exits_two
    broken = file("broken.dl", "relation r(a: symbol)\n")
    run = strata(broken)
    assert_equal 2, run.status
    assert_equal "", run.out
    assert_match(/\A#{Regexp.escape(broken)}:2:1: expected .*, found the end of the source\n\z/, run.err)
  end

  def test_a_file_that_cannot_be_read_exits_two
    missing = File.join(@dir, "missing.dl")
    assert_equal Run.new(status: 2, out: "", err: "#{missing}: cannot be read (ENOENT)\n"), strata(missing)
  end

  def test_a_rules_source_given_as_facts_is_refused
    run = strata(rules, "--facts", rules)
    assert_equal 2, run.status
    assert_match(/\A#{Regexp.escape(rules)}:1:\d+: /, run.err)
  end

  def test_the_limits_given_apply_to_the_check
    run = strata(rules, "--facts", facts, "--steps", "1")
    assert_equal 2, run.status
    assert_match(/\A#{Regexp.escape(rules)}:3:1: .*wide/, run.err)
  end

  def test_a_limit_that_is_not_positive_exits_two
    run = strata(rules, "--rows", "0")
    assert_equal Run.new(status: 2, out: "", err: "a limit is a positive Integer, not 0\n"), run
  end

  # Statistics

  # wide examines the three register rows and derives tv and mouse; tv
  # examines the one wide row whose id is :tv, and no register row.
  STATS_RULES = "#{RULES}forbid tv if wide(id: :tv), register(id: :nothing).\n"

  def test_verbose_writes_the_checks_totals_to_standard_error
    assert_equal Run.new(status: 0, out: "", err: "strata: 3 stated rows, 2 derived rows, 4 steps\n"),
                 strata(file("stats.dl", STATS_RULES), "--facts", facts, "-v")
  end

  def test_a_count_of_one_is_singular
    one = file("one.dl", "register(id: :tv, width: 16, note: \"tv\").\n")
    assert_equal "strata: 1 stated row, 1 derived row, 1 step\n", strata(rules, "-f", one, "--verbose").err
  end

  def test_verbose_twice_writes_a_line_for_each_node_and_constraint
    expected = "strata: 3 stated rows, 2 derived rows, 4 steps\n" \
               "strata: node register: 0 derived rows, 0 steps\n" \
               "strata: node wide: 2 derived rows, 3 steps\n" \
               "strata: constraint tv: 1 step\n"
    stats = file("stats.dl", STATS_RULES)
    assert_equal Run.new(status: 0, out: "", err: expected), strata(stats, "-f", facts, "-vv")
    assert_equal Run.new(status: 0, out: "", err: expected), strata(stats, "-f", facts, "-v", "--verbose")
  end

  # The constraint tv examines one wide row; the second tv examines the
  # three register rows. A shared label has a line for each constraint.
  def test_verbose_twice_writes_a_line_for_each_constraint_of_a_shared_label_in_statement_order
    shared = file("shared.dl", "#{STATS_RULES}forbid tv if register(id:), id = :nothing.\n")
    assert_equal "strata: 3 stated rows, 2 derived rows, 7 steps\n" \
                 "strata: node register: 0 derived rows, 0 steps\n" \
                 "strata: node wide: 2 derived rows, 3 steps\n" \
                 "strata: constraint tv: 1 step\n" \
                 "strata: constraint tv: 3 steps\n", strata(shared, "-f", facts, "-vv").err
  end

  def test_statistics_are_written_with_findings_and_mark_what_is_skipped
    misfit = file("misfit.dl", "#{FACTS}register(id: :big, width: 99, note: \"big\").\n")
    run = strata(file("stats.dl", STATS_RULES), "-f", misfit, "-vv")
    assert_equal 1, run.status
    assert_match(/does not fit its type\n\z/, run.out)
    assert_equal "strata: 4 stated rows, 0 derived rows, 0 steps\n" \
                 "strata: node register: 0 derived rows, 0 steps\n" \
                 "strata: node wide: 0 derived rows, 0 steps, skipped\n" \
                 "strata: constraint tv: 0 steps, skipped\n", run.err
  end

  def test_statistics_leave_the_answers_on_standard_output_as_they_are
    assert_equal Run.new(status: 0, out: "(id: :mouse)\n(id: :tv)\n", err: "strata: 3 stated rows, 2 derived rows, 3 steps\n"),
                 strata(rules, "-f", facts, "-q", "wide(id:)", "-v")
  end

  def test_a_check_crossing_a_limit_writes_no_statistics
    run = strata(rules, "--facts", facts, "--steps", "1", "-vv")
    assert_equal 2, run.status
    assert_equal 1, run.err.lines.size
    assert_match(/wide/, run.err)
  end

  def test_verbose_is_given_at_most_twice
    assert_usage_error strata(rules, "-v", "-v", "-v"), "--verbose is given more than twice"
    assert_usage_error strata(rules, "-vv", "-v"), "--verbose is given more than twice"
    assert_usage_error strata(rules, "-vv", "-vv"), "--verbose is given more than twice"
    assert_usage_error strata(rules, "-vv=1"), "invalid option: -vv=1"
  end

  # Queries

  def test_a_query_prints_each_answer_as_named_values_in_order
    run = strata(rules, "-f", facts, "--query", "register(id:, width: w), w > min", "--bind", "min=8")
    assert_equal Run.new(status: 0, out: "(id: :mouse, w: 16)\n(id: :tv, w: 16)\n", err: ""), run
  end

  def test_a_query_reads_derived_relations
    assert_equal "(id: :mouse)\n(id: :tv)\n", strata(rules, "-f", facts, "-q", "wide(id:)").out
  end

  def test_an_answer_quotes_strings_and_escapes_unprintable_bytes
    run = strata(rules, "-f", facts, "-q", "register(id:, note:)", "-b", "id=:status")
    assert_equal "(note: \"st\\xC3\\xA9tus\")\n", run.out
  end

  def test_a_query_without_answer_members_prints_an_empty_answer_when_it_holds
    assert_equal "()\n", strata(rules, "-f", facts, "-q", "wide(id: :tv)").out
    assert_equal Run.new(status: 0, out: "", err: ""), strata(rules, "-f", facts, "-q", "wide(id: :status)")
  end

  def test_binding_values_are_constants_as_facts_write_them
    query = ["-f", facts, "-q", "register(id:, width: w), w > min"]
    wide = "(id: :mouse, w: 16)\n(id: :tv, w: 16)\n"
    assert_equal wide, strata(rules, *query, "-b", "min=0x8").out
    assert_equal wide, strata(rules, *query, "-b", "min=0b1000").out
    assert_equal "(id: :mouse, w: 16)\n(id: :status, w: 8)\n(id: :tv, w: 16)\n", strata(rules, *query, "-b", "min=-1").out
    assert_equal "(id: :tv)\n", strata(rules, "-f", facts, "-q", "register(id:, note: n)", "-b", "n=\"tv\"").out
  end

  def test_a_binding_is_never_evaluated_as_ruby
    marker = File.join(@dir, "ran")
    run = strata(rules, "-f", facts, "-q", "register(id:, width: w), w > min", "-b", "min=system(\"touch #{marker}\")")
    assert_equal 2, run.status
    assert_equal "", run.out
    assert_match(/\A\(bind min\):1:1: expected a constant, found system\n\z/, run.err)
    refute_path_exists marker
  end

  def test_a_binding_must_be_one_constant
    run = strata(rules, "-q", "register(id:, width: w), w > min", "-b", "min=8 9")
    assert_equal Run.new(status: 2, out: "", err: "(bind min):1:3: expected the end of the value, found 9\n"), run
  end

  def test_a_binding_of_the_wrong_type_is_a_program_error
    run = strata(rules, "-f", facts, "-q", "register(id:, width: w), w > min", "-b", "min=:x")
    assert_equal 2, run.status
    assert_match(/\A\(query\):1:1: /, run.err)
  end

  def test_with_findings_the_query_is_not_run
    bad = file("bad.dl", "register(id: :a, width: 99, note: \"\").\n")
    run = strata(rules, "-f", bad, "-q", "register(id:)")
    assert_equal Run.new(status: 1, out: "#{bad}:1:1: register(id: :a, width: 99, note: \"\"): width does not fit its type\n", err: ""), run
  end

  def test_a_query_crossing_the_step_limit_exits_two
    run = strata(rules, "-f", facts, "-q", "register(id: a), register(id: b)", "--steps", "5")
    assert_equal 2, run.status
    assert_match(/\A\(query\):1:1: /, run.err)
  end

  def test_several_queries_are_answered_in_order_one_empty_line_between_blocks
    run = strata(rules, "-f", facts, "-q", "wide(id:)", "-q", "wide(id: :status)",
                 "-q", "register(id:, width: w), w < max", "-b", "max=9", "-q", "wide(id: :tv)")
    assert_equal Run.new(status: 0, out: "(id: :mouse)\n(id: :tv)\n\n\n(id: :status, w: 8)\n\n()\n", err: ""), run
  end

  def test_a_binding_binds_a_variable_of_the_query_before_it
    query = "register(id:, width: w), w < max"
    run = strata(rules, "-f", facts, "-q", query, "-b", "max=9", "-q", query, "-b", "max=17")
    assert_equal "(id: :status, w: 8)\n\n(id: :mouse, w: 16)\n(id: :status, w: 8)\n(id: :tv, w: 16)\n", run.out
  end

  def test_a_query_that_raises_leaves_standard_output_empty
    run = strata(rules, "-f", facts, "-q", "wide(id:)", "-q", "nope(id:)")
    assert_equal 2, run.status
    assert_equal "", run.out
    assert_match(/\A\(query\):1:1: /, run.err)
  end

  # TSV

  def test_tsv_writes_a_header_and_one_tab_separated_answer_a_line
    run = strata(rules, "-f", facts, "--format", "tsv", "-q", "register(id:, width: w, note:), w > min", "-b", "min=8")
    assert_equal Run.new(status: 0, out: "id\tw\tnote\nmouse\t16\tmouse\ntv\t16\ttv\n", err: ""), run
  end

  def test_tsv_escapes_backslash_tab_line_feed_and_carriage_return_only
    escaped = file("escaped.dl", "register(id: :esc, width: 1, note: \"a\\tb\\nc\\rd\\\\e\").\n")
    run = strata(rules, "-f", escaped, "-f", facts, "--format", "tsv", "-q", "register(id:, note:)")
    assert_equal "id\tnote\nesc\ta\\tb\\nc\\rd\\\\e\nmouse\tmouse\nstatus\tst\u00E9tus\ntv\ttv\n", run.out
  end

  def test_tsv_of_a_query_without_answer_members_is_an_empty_header_and_an_empty_line
    assert_equal "\n\n", strata(rules, "-f", facts, "--format", "tsv", "-q", "wide(id: :tv)").out
    assert_equal "\n", strata(rules, "-f", facts, "--format", "tsv", "-q", "wide(id: :status)").out
  end

  def test_tsv_writes_a_negative_integer_in_decimal
    signed = file("signed.dl", "relation n(v: -5..5).\nn(v: -3).\n")
    assert_equal "v\n-3\n", strata(signed, "--format", "tsv", "-q", "n(v:)").out
  end

  def test_tsv_blocks_of_several_queries_are_separated_by_an_empty_line
    run = strata(rules, "-f", facts, "--format", "tsv", "-q", "wide(id:)", "-q", "register(id: :tv, width: w)")
    assert_equal "id\nmouse\ntv\n\nw\n16\n", run.out
  end

  # Dumps

  DUMPED = "register(id: :mouse, width: 16, note: \"mouse\").\n" \
           "register(id: :status, width: 8, note: \"st\u00E9tus\").\n" \
           "register(id: :tv, width: 16, note: \"tv\").\n"

  def test_a_dump_writes_the_named_relations_rows_as_facts
    assert_equal Run.new(status: 0, out: DUMPED, err: ""), strata(rules, "-f", facts, "--dump", "register")
  end

  def test_a_dump_parses_back_through_facts
    dumped = file("dumped.dl", strata(rules, "-f", facts, "-d", "register").out)
    assert_equal Run.new(status: 0, out: DUMPED, err: ""), strata(rules, "-f", dumped, "-d", "register")
  end

  def test_dump_all_writes_every_relation_derived_ones_included
    assert_equal "#{DUMPED}wide(id: :mouse).\nwide(id: :tv).\n", strata(rules, "-f", facts, "--dump-all").out
    assert_equal strata(rules, "-f", facts, "-E").out, strata(rules, "-f", facts, "-d", "wide", "-d", "register").out
  end

  def test_a_dumped_derived_relation_given_back_as_facts_states_its_rows
    dumped = file("dumped.dl", strata(rules, "-f", facts, "-d", "wide").out)
    assert_equal Run.new(status: 0, out: "wide(id: :mouse).\nwide(id: :tv).\n", err: ""),
                 strata(rules, "-f", dumped, "-d", "wide")
  end

  def test_dump_and_dump_all_are_not_given_together
    assert_usage_error strata(rules, "-d", "nope", "-E"), "--dump and --dump-all are given together"
  end

  def test_a_dump_of_an_undeclared_relation_exits_two
    run = strata(rules, "-f", facts, "--dump", "nope")
    assert_equal 2, run.status
    assert_equal "", run.out
    assert_includes run.err, "nope"
  end

  def test_with_findings_nothing_is_dumped
    bad = file("bad.dl", "register(id: :a, width: 99, note: \"\").\n")
    expected = "#{bad}:1:1: register(id: :a, width: 99, note: \"\"): width does not fit its type\n"
    assert_equal Run.new(status: 1, out: expected, err: ""), strata(rules, "-f", bad, "-E")
  end

  # Usage

  def test_usage_mistakes_exit_two_with_the_usage_line
    assert_usage_error strata, "no rules source is given"
    assert_usage_error strata("--bogus"), "invalid option: --bogus"
    assert_usage_error strata(rules, "--query"), "missing argument: --query"
    assert_usage_error strata(rules, "-b", "x=1"), "--bind needs a --query before it"
    assert_usage_error strata(rules, "-b", "x=1", "-q", "wide(id: x)"), "--bind needs a --query before it"
    assert_usage_error strata(rules, "--format", "tsv"), "--format needs --query"
    assert_usage_error strata(rules, "-q", "wide(id:)", "--format", "xml"), "invalid argument: --format xml"
    assert_usage_error strata(rules, "-q", "wide(id:)", "--dump", "wide"), "a dump is not given together with a query"
    assert_usage_error strata(rules, "-q", "wide(id:)", "-E"), "a dump is not given together with a query"
    assert_usage_error strata(rules, "-q", "wide(id:)", "-b", "x"), "--bind wants NAME=VALUE, not x"
    assert_usage_error strata(rules, "-q", "wide(id:)", "-b", "x=1", "-b", "x=2"), "x is bound twice"
    assert_usage_error strata(rules, "--rows", "many"), "invalid argument: --rows many"
  end

  def test_only_the_listed_options_are_accepted_whole
    assert_usage_error strata(rules, "-x"), "invalid option: -x"
    assert_usage_error strata(rules, "-vvv"), "invalid option: -vvv"
    assert_usage_error strata(rules, "--fac", facts), "invalid option: --fac"
    assert_usage_error strata(rules, "--*-completion-bash=-"), "invalid option: --*-completion-bash=-"
  end

  def test_a_long_option_takes_its_value_after_an_equals_sign
    assert_equal strata(rules, "-f", facts, "-q", "wide(id:)").out, strata(rules, "--facts=#{facts}", "--query=wide(id:)").out
    assert_equal "(id: :tv)\n", strata(rules, "-f", facts, "-q", "register(id:, note: n)", "--bind=n=\"tv\"").out
    assert_usage_error strata(rules, "--dump-all=x"), "--dump-all takes no argument"
    assert_usage_error strata(rules, "-ffacts.dl"), "invalid option: -ffacts.dl"
  end

  def test_a_format_is_spelled_whole
    assert_usage_error strata(rules, "-q", "wide(id:)", "--format", "ts"), "invalid argument: --format ts"
    assert_equal "(id: :mouse)\n(id: :tv)\n", strata(rules, "-f", facts, "--format", "text", "-q", "wide(id:)").out
  end

  def test_a_query_is_never_evaluated_as_ruby
    marker = File.join(@dir, "ran")
    run = strata(rules, "-q", "system(\"touch #{marker}\")")
    assert_equal 2, run.status
    assert_match(/\A\(query\):1:/, run.err)
    refute_path_exists marker
  end

  def test_limits_are_decimal
    assert_usage_error strata(rules, "--rows", "0x10"), "invalid argument: --rows 0x10"
    assert_usage_error strata(rules, "--steps", "1_000"), "invalid argument: --steps 1_000"
    assert_equal Run.new(status: 0, out: "", err: ""), strata(rules, "-f", facts, "--rows", "010")
  end

  def test_the_rows_limit_given_applies_to_the_check
    run = strata(rules, "-f", facts, "--rows", "1")
    assert_equal 2, run.status
    assert_match(/\A#{Regexp.escape(rules)}:3:1: .*wide/, run.err)
  end

  def test_an_empty_binding_name_is_a_usage_error
    assert_usage_error strata(rules, "-q", "wide(id:)", "-b", "=1"), "--bind wants NAME=VALUE, not =1"
  end

  def test_usage_errors_escape_unprintable_bytes
    assert_usage_error strata(rules, "--\e[2J"), "invalid option: --\\x1B[2J"
  end

  def test_an_argument_that_is_not_utf8_is_a_source_error
    run = strata(rules, "-f", facts, "-q", "register(id:, note: n)", "-b", "n=\"\xFF\"".dup.force_encoding(Encoding::UTF_8))
    assert_equal 2, run.status
    assert_match(/\A\(bind n\):1:2: is not valid UTF-8\n\z/, run.err)
  end

  def test_a_path_that_is_not_ascii_prints_escaped_beside_text_that_is_not_ascii
    dir = File.join(@dir, "d\u00E9").tap { Dir.mkdir(_1) }
    bad = File.join(dir, "bad.dl").tap { File.write(_1, "register(id: :a, width: 99, note: \"\u00E9\").\n" * 2) }
    shown = "#{@dir}/d\\xC3\\xA9/bad.dl"
    row = "register(id: :a, width: 99, note: \"\\xC3\\xA9\")"
    expected = "#{shown}:1:1: #{row}: width does not fit its type\n#{shown}:2:1: #{row} is stated again, first at #{shown}:1:1\n"
    assert_equal Run.new(status: 1, out: expected, err: ""), strata(rules, "-f", bad)
  end

  def test_a_binding_name_that_is_not_ascii_is_an_error
    run = strata(rules, "-f", facts, "-q", "register(id:, note: n)", "-b", "\u00E9=\u00E9")
    assert_equal 2, run.status
    assert_match(/\A\(bind \\xC3\\xA9\):1:1: /, run.err)
  end

  def test_standard_input_is_never_read
    assert_equal Run.new(status: 2, out: "", err: "-: cannot be read (ENOENT)\n"), Dir.chdir(@dir) { strata("--", "-") }
  end

  def test_options_after_operands_are_options_whatever_the_environment
    ENV["POSIXLY_CORRECT"] = "1"
    assert_equal Run.new(status: 0, out: "", err: ""), strata(rules, "-f", facts)
  ensure
    ENV.delete("POSIXLY_CORRECT")
  end

  def test_an_answer_integer_is_decimal_whatever_its_column
    hex = file("hex.dl", "relation r(id: symbol, v: 0..0xff).\nr(id: :a, v: 0x1f).\n")
    assert_equal "(id: :a, v: 31)\n", strata(hex, "-q", "r(id:, v:)").out
  end

  def test_after_a_double_dash_every_argument_is_a_rules_source
    dashed = file("-rules.dl", RULES)
    Dir.chdir(@dir) { assert_equal Run.new(status: 0, out: "", err: ""), strata("--", "-rules.dl") }
    assert_path_exists dashed
    assert_equal Run.new(status: 2, out: "", err: "--: cannot be read (ENOENT)\n"), strata(rules, "-f", "--")
  end

  HELP = <<~TEXT
    Usage: strata [options] RULES.dl... [--facts FACTS.dl]...
      -f, --facts FILE         a facts source (repeatable)
      -q, --query TEXT         answer a query on the model (repeatable)
      -b, --bind NAME=VALUE    bind a variable of the query before it (repeatable)
          --format FORMAT      write answers as text (the default) or tsv
      -d, --dump RELATION      write a relation's rows as facts (repeatable)
      -E, --dump-all           write every relation's rows as facts
          --rows N             the most rows the rules may derive
          --steps N            the most steps the check may take
      -v, --verbose            print check statistics to stderr; -vv in detail
      -h, --help               print this text and exit
      -V, --version            print the version and exit
  TEXT

  def test_help_prints_the_usage_and_every_option
    assert_equal Run.new(status: 0, out: HELP, err: ""), strata("--help")
  end

  def test_help_is_given_once_the_whole_line_is_read
    assert_usage_error strata("--help", "--bogus"), "invalid option: --bogus"
    assert_usage_error strata("--help", "-q"), "missing argument: -q"
    assert_usage_error strata("-h", "--help"), "--help is given twice"
    assert_usage_error strata("-V", "--version"), "--version is given twice"
    assert_equal HELP, strata("-h", "-V").out
  end

  def test_an_option_that_is_not_repeatable_is_given_once
    assert_usage_error strata(rules, "--rows", "10", "--rows", "1000000"), "--rows is given twice"
    assert_usage_error strata(rules, "-q", "wide(id:)", "--format", "tsv", "--format", "text"), "--format is given twice"
    assert_usage_error strata(rules, "-E", "--dump-all"), "--dump-all is given twice"
  end

  def test_a_value_spelled_like_an_option_is_a_value
    run = strata(rules, "-q", "--help")
    assert_equal 2, run.status
    assert_match(/\A\(query\):1:\d+: /, run.err)
  end

  def test_a_lone_dash_names_a_file
    assert_equal Run.new(status: 2, out: "", err: "-: cannot be read (ENOENT)\n"), Dir.chdir(@dir) { strata("-") }
  end

  def test_version_prints_the_version
    assert_equal Run.new(status: 0, out: "strata #{Strata::VERSION}\n", err: ""), strata("-V")
    assert_equal strata("-V"), strata("--version")
    assert_equal strata("--help"), strata("-h")
  end

  def test_the_executable_exits_two_when_its_output_is_broken
    Open3.popen3(RbConfig.ruby, File.join(ROOT, "exe", "strata"), rules, "-f", facts, "-E") do |input, out, err, thread|
      [input, out].each(&:close)
      assert_match(/\Astrata: Errno::EPIPE: /, err.read)
      assert_equal 2, thread.value.exitstatus
    end
  end

  def test_the_executable_exits_two_when_standard_error_is_closed
    pid = Process.spawn(RbConfig.ruby, File.join(ROOT, "exe", "strata"), "--bogus", out: File::NULL, err: :close)
    assert_equal 2, Process.wait2(pid).last.exitstatus
  end

  def test_the_executable_runs_the_command
    bad = file("bad.dl", "register(id: :a, width: 99, note: \"\").\n")
    out, err, status = Open3.capture3(RbConfig.ruby, File.join(ROOT, "exe", "strata"), rules, "-f", bad)
    assert_equal ["#{bad}:1:1: register(id: :a, width: 99, note: \"\"): width does not fit its type\n", "", 1],
                 [out, err, status.exitstatus]
  end
end
