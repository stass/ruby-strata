# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

require_relative "errors"
require_relative "lexer"

module Strata
  # Ruby values given to Strata through the interface (LANGUAGE.md R10,
  # R56): an Integer of magnitude below 2^64, a Symbol the language can
  # spell, or a valid UTF-8 or US-ASCII String of at most 65,536 bytes
  # holding no control character but tab, line feed and carriage return.
  module Value
    NAME = /\A#{Lexer::NAME}\z/
    CONTROL = /[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/
    ENCODINGS = [Encoding::UTF_8, Encoding::US_ASCII].freeze
    private_constant :NAME, :CONTROL, :ENCODINGS

    module_function

    # The value, when it is a Strata value; raises ValueError saying why
    # otherwise. The message quotes an integer or a symbol, and describes
    # anything else by its class and fault, so no caller object is
    # printed.
    def check(value)
      fault = fault(value)
      raise ValueError.new("#{fault}, not a Strata value", value:) if fault

      value
    end

    # What keeps a value from being a Strata value, or nil when nothing
    # does. A string's encoding is checked before any pattern is matched,
    # which a string in an encoding incompatible with ASCII would refuse.
    def fault(value)
      case value
      in Integer then "#{value} is 2^64 or more in magnitude" unless value.abs < Lexer::INTEGER_LIMIT
      in Symbol then "#{value.inspect} is not a name" unless ENCODINGS.include?(value.encoding) && NAME.match?(value.name)
      in String then string_fault(value)
      else "a #{value.class}"
      end
    end

    def string_fault(string)
      if !ENCODINGS.include?(string.encoding) then "a string in #{string.encoding}"
      elsif !string.valid_encoding? then "a string not valid in #{string.encoding}"
      elsif string.bytesize > Lexer::STRING_LIMIT then "a string of #{string.bytesize} bytes"
      elsif CONTROL.match?(string) then "a string holding a control character"
      end
    end
    private_class_method :fault, :string_fault
  end
end
