# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

# Strata, a stratified Datalog with typed, named columns, run in the Ruby
# process that uses it. The language is LANGUAGE.md and the design
# docs/design.md, paths from the repository root. The library uses the
# Ruby standard library only.

require_relative "strata/errors"
require_relative "strata/source"
require_relative "strata/syntax"
require_relative "strata/lexer"
require_relative "strata/parser"
require_relative "strata/declarations"
require_relative "strata/checker"
require_relative "strata/program"
require_relative "strata/findings"
require_relative "strata/database"

module Strata
  module_function

  # The Program of the given rules sources: files, read from disk, then
  # text, one String or a list of them, each named "(text)". Building
  # stops at the first error, of the first stage that has one (R46):
  # every source is read, then every source is parsed to its end, then
  # the program is checked.
  def program(files: [], text: [])
    sources = Source.numbered([*files.map { Source.from_file(_1) }, *Array(text).map { Source.from_text(_1) }])
    Program.build(Parser.parse(sources, role: :rules), sources: sources.map(&:name))
  end

  # The Database of a program and its facts sources: files, then text, as
  # for a program (R2, R23).
  def database(program, files: [], text: []) = Database.build(program, files:, text:)

  # The statements of one source text, in the role given (R2): :rules or
  # :facts.
  def parse(text, role: :rules, name: Source::TEXT_NAME) =
    Parser.parse([Source.from_text(text, name:)], role:)
end
