# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

require "rake/testtask"

# Source files that must be ASCII-only; Markdown prose is exempt.
SOURCES = FileList["Rakefile", "*.gemspec", "exe/*", "{lib,test}/**/*.rb"].to_a.freeze

Rake::TestTask.new(:test) do |t|
  t.libs = ["lib"]
  t.test_files = FileList["test/test_*.rb"]
  t.warning = true
end

desc "Check that every source file is ASCII-only"
task "check-ascii" do
  offenders = SOURCES.reject { File.binread(_1).ascii_only? }
  abort "non-ASCII source files:\n  #{offenders.join("\n  ")}" unless offenders.empty?
  puts "check-ascii: #{SOURCES.size} files ASCII-only"
end

desc "Run the test suite and the ASCII check"
task check: [:test, "check-ascii"]

task default: :check
