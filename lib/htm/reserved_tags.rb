# frozen_string_literal: true

require_relative 'errors'
require_relative 'namespace'

class HTM
  # ReservedTags' field (the class is below)
  ReservedTags = Data.define(:prefixes)

  # Tags that belong to the application: the models must leave them alone.
  #
  # An application can have tags that come from its documents, such as those
  # somebody wrote into a note. They are known by what they begin with: a tag
  # is reserved when it is one of the prefixes, or below one. HTM does not show
  # reserved tags to a model, takes none from a model's answer, and its robot
  # teams neither merge them nor group memories by them. The application itself
  # adds and removes them as it does any other tag, and searches find them.
  #
  # The prefixes of a namespace are those of tag.reserved_prefixes, which hold
  # in every namespace, and those HTM.config.reserved_tag_prefixes returns for it.
  #
  # @example
  #   HTM.configure { it.reserved_tag_prefixes = ->(namespace) { namespace == 'notes' ? ['obsidian'] : [] } }
  #   HTM.with_namespace('notes') { HTM::ReservedTags.here.include?('obsidian:garden') } # => true
  #
  class ReservedTags
    FORMAT = /\A[a-z0-9-]+(:[a-z0-9-]+)*\z/

    # @param prefixes [Array<String>] tag names, with or without a colon at the end
    # @return [ReservedTags]
    # @raise [HTM::ValidationError] for one that no tag could begin with
    def self.build(prefixes) = new(prefixes: prefixes.map { prefix!(it) }.uniq)

    # @param value [String, Symbol]
    # @return [String] without a colon at the end
    # @raise [HTM::ValidationError]
    def self.prefix!(value)
      prefix = value.to_s.delete_suffix(':')
      return prefix if prefix.match?(FORMAT)

      raise HTM::ValidationError, "reserved tag prefix #{value.inspect} must be lowercase with hyphens, using colons for hierarchy"
    end

    # @param namespace [String]
    # @return [ReservedTags] those of one namespace
    def self.of(namespace)
      config = HTM.config
      build([*config.tag_reserved_prefixes, *config.reserved_tag_prefixes&.call(namespace)])
    end

    # @return [ReservedTags] those of the namespace written to
    def self.here = of(HTM::Namespace.home)

    # SQL that is true for the reserved tags among the rows that may be read.
    # Each namespace has its own, also when several are read at once.
    #
    # @param table [String] the tags table, or its alias
    # @return [String] 'FALSE' when none is reserved
    def self.sql(table)
      conditions = namespaces.filter_map do |namespace|
        names = of(namespace).name_sql("#{table}.name") or next
        "(#{table}.namespace = #{HTM.db.literal(namespace)} AND #{names})"
      end
      conditions.empty? ? 'FALSE' : "(#{conditions.join(' OR ')})"
    end

    # @return [Array<String>] the namespaces read now
    def self.namespaces
      reads = HTM::Namespace.current.reads
      reads == HTM::Namespace::ALL ? HTM.db[:tags].distinct.select_map(:namespace) : reads
    end
    private_class_method :namespaces

    # @param name [String] of a tag
    # @return [Boolean]
    def include?(name) = prefixes.any? { |prefix| "#{name}:".start_with?("#{prefix}:") }

    # @param names [Array<String>] of tags
    # @return [Array<String>] those that are not reserved
    def without(names) = names.reject { include?(it) }

    # @param column [String] with the names of tags
    # @return [String, nil] SQL that is true for these; nil when there is no prefix
    def name_sql(column)
      return if prefixes.empty?

      db = HTM.db
      "(#{prefixes.map { "#{column} = #{db.literal(it)} OR starts_with(#{column}, #{db.literal("#{it}:")})" }.join(' OR ')})"
    end
  end
end
