# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = "strata"
  spec.version = "0.0.1"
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
  spec.required_ruby_version = ">= 3.2"
  spec.files = IO.popen(%w[git ls-files -z -- lib LANGUAGE.md README.md LICENSE], chdir: __dir__, &:read).split("\0")
  spec.require_paths = ["lib"]
end
