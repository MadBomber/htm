# frozen_string_literal: true

require_relative 'source'

class HTM
  module Domain
    # Reads RDF written as N-Triples: one statement per line, so it needs no
    # RDF library and no more memory than a line. Nothing is resolved or fetched.
    module NTriples
      IRI = /<([^<>"{}|^`\\\s]*)>/
      # subject predicate object . where the object is an IRI, a blank node or a literal with a language or a type
      STATEMENT = /\A\s*(?:#{IRI}|_:\S+)\s+#{IRI}\s+(?:#{IRI}|_:\S+|"((?:\\.|[^"\\])*)"(?:@([A-Za-z0-9-]+)|\^\^<[^>]*>)?)\s*\.\s*(?:#.*)?\z/
      IGNORED = /\A\s*(?:#.*)?\z/
      ESCAPES = { 't' => "\t", 'b' => "\b", 'n' => "\n", 'r' => "\r", 'f' => "\f" }.freeze

      module_function

      # @param file [String, Pathname]
      # @yieldparam subject [String, nil] an IRI; nil for a blank node
      # @yieldparam predicate [String] an IRI
      # @yieldparam object [String, Array(String, String), nil] an IRI, [text, language or nil], or nil for a blank node
      # @return [void]
      # @raise [HTM::DomainError] naming the first line that is not N-Triples
      def each(file)
        Source.lines(file).with_index(1) do |line, number|
          next if line.match?(IGNORED)

          subject, predicate, iri, text, language = parts(line, "#{file} line #{number}")
          yield subject, predicate, iri || (text && [unescape(text), language])
        end
      end

      # @param line [String]
      # @param place [String] where it is, for the error
      # @return [Array(String, String, String, String, String)] subject, predicate, object IRI,
      #   object text and its language; nil where a part is not there
      # @raise [HTM::DomainError] when the line is not a statement
      def parts(line, place)
        line.match(STATEMENT)&.captures or
          raise HTM::DomainError, "#{place} is not N-Triples (Turtle and RDF/XML must be converted first): #{line[0, 80]}"
      end

      # @param text [String] a literal as N-Triples writes it
      # @return [String]
      def unescape(text)
        text.gsub(/\\(?:u(\h{4})|U(\h{8})|(.))/) do
          short, long, letter = Regexp.last_match.captures
          letter ? ESCAPES.fetch(letter, letter) : [(short || long).hex].pack('U')
        end
      end
    end
  end
end
