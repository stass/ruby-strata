# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

require_relative "lib/strata/version"

# The gem is strata-datalog, since rubygems.org has an unrelated strata;
# the library is still required as "strata" (docs/design.md section 10).
Gem::Specification.new do |spec|
  spec.name = "strata-datalog"
  spec.version = Strata::VERSION
  spec.authors = ["Stanislav Sedov"]
  spec.email = ["stas@deglitch.com"]
  spec.summary = "An in-process Datalog engine with typed relations and Ruby Data rows"
  spec.description = <<~TEXT
    Strata is a stratified Datalog engine run in the Ruby process that uses
    it. Every relation is declared with named, typed columns; rows are Ruby
    Data values; a database is an immutable value whose check returns
    structured findings.
  TEXT
  spec.license = "MIT"
  spec.homepage = "https://github.com/stass/ruby-strata"
  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "source_code_uri" => spec.homepage,
    "rubygems_mfa_required" => "true"
  }
  spec.required_ruby_version = ">= 3.2"
  spec.files = IO.popen(%w[git ls-files -z -- exe lib LANGUAGE.md README.md LICENSE], chdir: __dir__, &:read).split("\0")
  spec.bindir = "exe"
  spec.executables = ["strata"]
  spec.require_paths = ["lib"]
end
