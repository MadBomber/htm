# frozen_string_literal: true

require_relative 'errors'

class HTM
  # The namespace every query runs in
  #
  # A namespace is a hard boundary: what is remembered in one is never read,
  # linked or changed from another. The current one is held in fiber storage,
  # which the fibers and threads started below it inherit, and every model
  # and every SQL statement takes its condition from here. Code between HTM
  # and the database therefore does not pass a namespace along, and cannot
  # forget to.
  #
  # Outside any HTM call the current namespace is HTM.config.namespace.
  #
  # Statements written as text name the tables to limit with
  # IN_NAMESPACE(alias), which {fetch} replaces. PostgreSQL has no such
  # function, so a statement sent without {fetch} fails and does not leak.
  #
  # @example Use the models directly in one namespace
  #   HTM.with_namespace('customer-42') { HTM::Models::Node.count }
  #
  module Namespace
    DEFAULT = 'default'
    ALL     = :all
    STORAGE = :htm_namespace
    MARKER  = /\bIN_NAMESPACE\((\w+)\)/

    MAX_LENGTH = 255

    # Names go into SQL text, so quotes, "?" and ":" (Sequel's placeholders) are not allowed
    FORMAT = %r{\A[\p{L}\p{N}][\p{L}\p{N}_.@/+-]*\z}

    # What one piece of work writes to and reads from
    #
    # @!attribute [r] home
    #   @return [String] the namespace written to
    # @!attribute [r] reads
    #   @return [Array<String>, :all] the namespaces read
    #
    Scope = Data.define(:home, :reads) do
      def initialize(home:, reads: [home]) = super

      # @return [Boolean] whether another namespace than home is read
      def wide? = reads != [home]

      # @param name [String]
      # @return [Boolean]
      def include?(name) = reads == ALL || reads.include?(name)

      # @param column [Sequel::SQL::Expression, Symbol]
      # @return [Sequel::SQL::Expression, true] the rows that may be read
      def condition(column)
        case reads
        in ALL then true
        in [name] then Sequel.expr(column => name)
        else Sequel.expr(column => reads)
        end
      end

      # @param table [String, nil] table or alias
      # @return [String] {condition} as SQL text
      def sql(table = nil)
        return 'TRUE' if reads == ALL

        column = [table, 'namespace'].compact.join('.')
        names  = reads.map { "'#{it.gsub("'", "''")}'" }
        names.one? ? "#{column} = #{names.first}" : "#{column} IN (#{names.join(', ')})"
      end
    end

    class << self
      # @return [Scope]
      def current = Fiber[STORAGE] || Scope.new(home: name!(HTM.config.namespace))

      # @return [String] the namespace written to
      def home = current.home

      # Run the block in one namespace, and in no other
      #
      # @param name [String, nil] nil keeps to the current home
      # @return [Object] what the block returns
      def with(name, &) = using(Scope.new(home: name || home), &)

      # Let the block read other namespaces; it still writes to its own
      #
      # @param reads [Array<String>, :all, nil] nil changes nothing
      # @return [Object] what the block returns
      def reading(reads, &) = using(reads ? current.with(reads:) : current, &)

      # Run the block in a namespace, unless it is already the one written
      # to: a recall that reads several stays as it is.
      #
      # @param name [String, nil] nil changes nothing
      # @return [Object] what the block returns
      def within(name, &) = name.nil? || name == home ? yield : with(name, &)

      # @param scope [Scope]
      # @return [Object] what the block returns
      def using(scope)
        previous = Fiber[STORAGE]
        Fiber[STORAGE] = scope
        yield
      ensure
        Fiber[STORAGE] = previous
      end

      # @param table [String, nil] table or alias
      # @return [String] SQL condition for the current namespace
      def sql(table = nil) = current.sql(table)

      # @param table [Symbol]
      # @return [Sequel::SQL::Expression, true] the same as an expression
      def condition(table) = current.condition(Sequel[table][:namespace])

      # @param statement [String] SQL with IN_NAMESPACE(alias) markers
      # @return [String] the SQL for the current namespace
      def expand(statement) = statement.gsub(MARKER) { sql(Regexp.last_match(1)) }

      # HTM.db.fetch in the current namespace. The markers are replaced in
      # the statement itself, never in its arguments: text that comes from a
      # user must be an argument.
      #
      # @param statement [String] SQL with IN_NAMESPACE(alias) markers
      # @return [Sequel::Dataset]
      def fetch(statement, *arguments) = HTM.db.fetch(expand(statement), *arguments)

      # @param value [String, Symbol]
      # @return [String] a valid namespace name
      # @raise [HTM::ValidationError]
      def name!(value)
        name = value.to_s
        problem = problem_with(name)
        raise HTM::ValidationError, "namespace #{value.inspect} #{problem}" if problem

        name
      end

      # @param value [String, Symbol, Array, nil] a name, several names, :all or nil
      # @return [Array<String>, :all, nil]
      # @raise [HTM::ValidationError]
      def reads!(value)
        return value if value.nil? || value == ALL

        names = Array(value).map { name!(it) }.uniq
        raise HTM::ValidationError, 'namespace needs at least one name' if names.empty?

        names
      end

      # Every namespace that holds a node or has had a robot
      #
      # @return [Hash{String => Integer}] name => active nodes
      def counts
        HTM.db.fetch(<<~SQL).as_hash(:namespace, :nodes)
          SELECT namespace, sum(active)::bigint AS nodes
          FROM (SELECT namespace, count(*) FILTER (WHERE deleted_at IS NULL) AS active FROM nodes GROUP BY namespace
                UNION ALL SELECT DISTINCT namespace, 0 FROM robots) held
          GROUP BY namespace ORDER BY namespace
        SQL
      end

      private

      def problem_with(name)
        return "is reserved: it means every namespace" if name.casecmp?(ALL.to_s)
        return "is longer than #{MAX_LENGTH} characters" if name.length > MAX_LENGTH

        "must start with a letter or digit and hold only letters, digits and _ . @ / + -" unless name.match?(FORMAT)
      end
    end

    # Runs public methods of a class in the namespace of the object
    #
    # The object's namespace is its `namespace`. The methods are wrapped by a
    # prepended module, so a method cannot be added to the class and left out
    # as long as the class passes all of its public methods.
    module Bound
      # The kind of module that does it, to tell it from other wrappers
      class Wrapper < Module; end

      # @param target [Class]
      # @param methods [Array<Symbol>]
      # @param entry [Symbol] :with, or :within to leave a wider read as it is
      # @return [void]
      def self.wrap(target, methods, entry: :with)
        target.prepend(wrapper(methods, entry))
      end

      # A dataset is run later, by the caller, so it takes its namespaces along
      #
      # @param result [Object]
      # @return [Object] result, or the dataset fixed to the current scope
      def self.fixed(result)
        result.respond_to?(:in_scope) ? result.in_scope(HTM::Namespace.current) : result
      end

      # @return [Wrapper]
      def self.wrapper(methods, entry)
        Wrapper.new do
          methods.each do |name|
            define_method(name) do |*args, **options, &block|
              HTM::Namespace.public_send(entry, namespace) { Bound.fixed(super(*args, **options, &block)) }
            end
          end
        end
      end
    end
  end
end
