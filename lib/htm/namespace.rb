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

    # What makes a name valid
    module Name
      MAX_LENGTH = 255

      # Names go into SQL text, so quotes, "?" and ":" (Sequel's placeholders) are not allowed
      FORMAT = %r{\A[\p{L}\p{N}][\p{L}\p{N}_.@/+-]*\z}

      # @param name [String]
      # @return [String, nil] what is wrong with it
      def self.problem(name)
        return 'is reserved: it means every namespace' if name.casecmp?(ALL.to_s)
        return "is longer than #{MAX_LENGTH} characters" if name.length > MAX_LENGTH

        'must start with a letter or digit and hold only letters, digits and _ . @ / + -' unless name.match?(FORMAT)
      end
    end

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
        case reads.map { "'#{it.gsub("'", "''")}'" }
        in [name] then "#{column} = #{name}"
        in names then "#{column} IN (#{names.join(', ')})"
        end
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
      def with(name, &) = using(Scope.new(home: chosen(name)), &)

      # {with} for a name that has to be given: HTM.with_namespace
      #
      # @param name [String]
      # @return [Object] what the block returns
      # @raise [HTM::ValidationError] for an invalid name
      def enter(name, &) = with(name!(name), &)

      # Run the block in the namespace of a row, if the row's is known
      #
      # @param name [String, nil] nil changes nothing
      # @return [Object] what the block returns
      def own(name, &) = name.nil? ? yield : with(name, &)

      # @param name [String, Symbol, nil] what a caller asked for
      # @return [String] it, or the current home when it is nil
      # @raise [HTM::ValidationError]
      def chosen(name) = name!([name, home].compact.first)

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
      def fetch(statement, *) = HTM.db.fetch(expand(statement), *)

      # @param value [String, Symbol]
      # @return [String] a valid namespace name
      # @raise [HTM::ValidationError]
      def name!(value)
        name = value.to_s
        problem = Name.problem(name)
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
    end

    # For an object that works in the namespace it was made in
    module Resident
      # @return [String]
      attr_reader :namespace

      private

      # @param name [String, nil] nil: the current namespace
      # @return [void]
      def reside(name)
        @namespace = HTM::Namespace.chosen(name)
      end
    end

    # Datasets of the models that belong to a namespace (HTM::Models::Namespaced)
    module ScopedDataset
      # Sequel's unfiltered, still limited to the namespace
      def unfiltered = super.where(model.namespace_condition)

      # @param name [String]
      # @return [Sequel::Dataset] the dataset, fixed to one namespace
      def in_namespace(name) = in_scope(Scope.new(home: name))

      # @param scope [Scope]
      # @return [Sequel::Dataset] the dataset, fixed to what the scope reads
      def in_scope(scope) = clone(htm_namespace: scope)

      # @return [Sequel::Dataset] the dataset without the boundary, for upkeep of the whole table
      def across_namespaces = in_scope(Scope.new(home: '', reads: ALL))
    end

    # Runs public methods of a class in the namespace of the object
    #
    # The object's namespace is its `namespace`. Each method is replaced in
    # the class by one that calls it there. The class therefore wraps its
    # methods after it has defined them, and passes all of its public ones,
    # so that none is left out.
    #
    # The methods are not wrapped by a prepended module: tools that stub a
    # method for every instance alias it in the class, and the wrapper would
    # afterwards call itself without end.
    module Bound
      # What was replaced: { class => { method name => Pair } }
      REPLACED = Hash.new { |classes, target| classes[target] = {} }

      # A method as the class defined it, and the one that took its place
      Pair = Data.define(:original, :replacement)

      # @param target [Class]
      # @param methods [Array<Symbol>]
      # @param entry [Symbol] :with, :within to leave a wider read as it is, or :own for a row
      # @return [void]
      def self.wrap(target, methods, entry: :with)
        methods.each { |name| REPLACED[target][name] = replace(target, target.instance_method(name), entry) }
      end

      # @param target [Class]
      # @param name [Symbol]
      # @return [UnboundMethod] the method as it was written, with its parameters
      # @raise [KeyError] when it is not wrapped
      def self.original(target, name) = REPLACED[target].fetch(name).original

      # @param target [Class]
      # @param original [UnboundMethod]
      # @param entry [Symbol]
      # @return [Pair]
      def self.replace(target, original, entry)
        name = original.name
        # Ruby warns when a method is redefined, not when it is defined anew
        target.send(:remove_method, name) if target.method_defined?(name, false)
        target.define_method(name) do |*args, **options, &block|
          HTM::Namespace.public_send(entry, namespace) { Bound.fixed(original.bind_call(self, *args, **options, &block)) }
        end
        Pair.new(original:, replacement: target.instance_method(name))
      end

      # A dataset is run later, by the caller, so it takes its namespaces along
      #
      # @param result [Object]
      # @return [Object] result, or the dataset fixed to the current scope
      def self.fixed(result)
        case result
        when ScopedDataset then result.in_scope(HTM::Namespace.current)
        else result
        end
      end
    end
  end
end
