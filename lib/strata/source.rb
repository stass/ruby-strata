# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Stanislav Sedov <stas@deglitch.com>
# frozen_string_literal: true

require_relative "errors"

module Strata
  # A source text that passed R1: valid UTF-8, no NUL, at most MAX_BYTES
  # long. name is its file path, or the name given with a source text, "(text)" if none;
  # order is its position among the sources of a database (R22).
  Source = Data.define(:name, :text, :order)

  class Source
    MAX_BYTES = 16_777_216
    TEXT_NAME = "(text)"

    def initialize(name:, text:, order: 0) = super

    def self.from_text(text, name: TEXT_NAME) = new(name:, text: checked(text.b, name))

    # The Sources of text given as one String or a list of them. A String
    # name names every one of them; a list of names names them in order and
    # must be as long as the list of texts.
    def self.from_texts(text, name: TEXT_NAME)
      texts = Array(text)
      names = name.is_a?(Array) ? name : Array.new(texts.size, name)
      raise ArgumentError, "#{names.size} names for #{texts.size} texts" unless names.size == texts.size

      texts.zip(names).map { |source, source_name| from_text(source, name: source_name) }
    end

    # The sources with their order, counted from first.
    def self.numbered(sources, first: 0) = sources.each_with_index.map { |source, index| source.with(order: first + index) }

    # Reads at most one byte past the limit, so a huge file costs no more
    # than a source just over it.
    def self.from_file(path)
      bytes = File.open(path, "rb") { _1.read(MAX_BYTES + 1) } || "".b
      new(name: path, text: checked(bytes, path))
    rescue SystemCallError, IOError => e
      raise SourceError.new("cannot be read (#{e.class.name.split('::').last})", file: path)
    end

    def self.checked(bytes, name)
      raise SourceError.new("is longer than #{MAX_BYTES} bytes", file: name) if bytes.bytesize > MAX_BYTES

      text = bytes.dup.force_encoding(Encoding::UTF_8)
      raise SourceError.new("is not valid UTF-8", at: locate(text, first_invalid_byte(text), name)) unless text.valid_encoding?

      nul = text.index("\0")
      raise SourceError.new("holds a NUL character", at: locate(text, text[0, nul].bytesize, name)) if nul

      text.freeze
    end

    def self.first_invalid_byte(text) = text.each_char.lazy.take_while(&:valid_encoding?).sum(&:bytesize)

    # The location of the byte at offset; the bytes before it are valid UTF-8.
    def self.locate(text, offset, name)
      before = text.byteslice(0, offset)
      line_start = before.rindex("\n")&.+(1) || 0
      Location.new(file: name, line: before.count("\n") + 1, column: before.length - line_start + 1)
    end

    private_class_method :checked, :first_invalid_byte, :locate
  end
end
