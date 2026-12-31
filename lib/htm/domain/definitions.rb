# frozen_string_literal: true

class HTM
  module Domain
    # One entity type of a profile
    #
    # name        - as stored in entities.entity_type ("gene")
    # description - one line saying what it covers; nil when none is given
    # same_as     - the terms of published standards it stands for
    #               (["biolink:Gene"]); recorded, never interpreted
    TypeDef = Data.define(:name, :description, :same_as) do
      # @param entry [Hash] String-keyed, as a profile file gives it
      # @return [TypeDef]
      def self.from(entry)
        new(name: entry['name'], description: entry['description'], same_as: Array(entry['same_as']))
      end

      def initialize(name:, description: nil, same_as: []) = super

      # @return [String] "gene: A gene or its protein product", or the bare name
      def to_line = [name, description].compact.join(': ')
    end

    # The entity types one predicate relates: any of +subject+ to any of +object+
    Signature = Data.define(:subject, :object) do
      # @param subject_type [String]
      # @param object_type [String]
      # @return [Boolean]
      def allows?(subject_type, object_type) = subject.include?(subject_type) && object.include?(object_type)
    end

    # One predicate of a profile
    #
    # signatures - the type pairs it accepts, one Signature per profile that
    #              has the predicate; they are kept apart, so merging two
    #              profiles never allows a pair neither of them allows
    PredicateDef = Data.define(:name, :description, :same_as, :signatures) do
      # @param entry [Hash] String-keyed, as a profile file gives it
      # @return [PredicateDef]
      def self.from(entry)
        signature = Signature.new(subject: Array(entry['subject']), object: Array(entry['object']))
        new(name: entry['name'], description: entry['description'], same_as: Array(entry['same_as']), signatures: [signature])
      end

      def initialize(name:, signatures:, description: nil, same_as: []) = super

      # @param subject_type [String]
      # @param object_type [String]
      # @return [Boolean]
      def allows?(subject_type, object_type) = signatures.any? { it.allows?(subject_type, object_type) }

      # The same predicate accepting what +other+ accepts too
      #
      # @param other [PredicateDef] of the same name, from another profile
      # @return [PredicateDef] with this one's description and same_as
      def merge(other) = with(signatures: signatures | other.signatures)
    end
  end
end
