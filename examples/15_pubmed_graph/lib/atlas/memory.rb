# frozen_string_literal: true

module Atlas
  # The HTM instances the application uses. An instance has working memory,
  # which is not made for several threads, so each is used under a lock.
  module Memory
    READER = 'Atlas Reader'

    @instances = {}
    @locks     = Hash.new { |hash, name| hash[name] = Monitor.new }
    @guard     = Monitor.new

    module_function

    # @param robot_name [String] starts with "Atlas", which keeps it out of the graph
    # @param namespace [String, nil] nil: where the articles are
    # @yieldparam htm [HTM]
    # @return [Object] the block's value
    #
    # @example
    #   Atlas::Memory.with { |htm| htm.recall('leukemia', strategy: :hybrid, raw: true) }
    def with(robot_name = READER, namespace: nil)
      key  = [robot_name, namespace]
      lock = @guard.synchronize { @locks[key] }
      lock.synchronize { yield(@instances[key] ||= HTM.new(robot_name:, namespace:)) }
    end

    # Makes every instance search again. Each keeps the results of its recalls
    # for some minutes and does not notice what another one changed.
    #
    # @return [void]
    def forget_recalls
      @guard.synchronize { @instances.keys }.each { |name, namespace| with(name, namespace:) { it.long_term_memory.clear_cache! } }
    end
  end
end
