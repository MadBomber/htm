# Testing Guide

HTM follows a comprehensive testing philosophy to ensure reliability, correctness, and maintainability. This guide covers everything you need to know about testing HTM.

## Testing Philosophy

### Core Principles

HTM's testing approach is guided by these principles:

1. **Test Everything**: Every feature must have corresponding tests
2. **Test in Isolation**: Methods should be testable independently
3. **Test Real Scenarios**: Integration tests with actual database
4. **Test Edge Cases**: Don't just test the happy path
5. **Keep Tests Fast**: Optimize for quick feedback loops
6. **Keep Tests Clear**: Tests are documentation

### Test-Driven Development

We encourage (but don't strictly require) test-driven development:

1. **Write the test first** - Define expected behavior
2. **Watch it fail** - Ensure the test actually tests something
3. **Implement the feature** - Make the test pass
4. **Refactor** - Clean up while tests keep you safe

## Test Suite Overview

HTM uses **Minitest** as its testing framework. Every `test/**/*_test.rb` file belongs to the suite: the top level of `test/` plus `test/bench/`, `test/loaders/`, `test/models/`, `test/robots/` and `test/examples/`. `test/data/` holds input files the tests read.

### Unit Tests

**Purpose**: Test individual methods and classes in isolation

**Characteristics**:

- Fast execution (milliseconds)
- No database required
- LLM calls replaced by the mocks in `test/test_helper.rb`
- Test logic and behavior

**Example**: `test/working_memory_test.rb`, `test/embedding_service_test.rb`, `test/loaders/markdown_chunker_test.rb`

### Database Tests

**Purpose**: Test full workflows against PostgreSQL

**Example**: `test/integration_test.rb`, `test/models/*_test.rb`, `test/timeline_test.rb`

**Characteristics**:

- Slower execution
- Require the `htm_test` database (tests call `skip_without_database` in `setup`, so they skip when it is unavailable)
- Use the same mocked embedding, tag and proposition generators, so no LM Studio server is needed
- Test database interactions and real-world scenarios

## Running Tests

### Run All Tests

```bash
# Using asgard (recommended): always runs against htm_test
asgard test

# One file, or matching tests
asgard test test/tag_service_test.rb -n /parent/

# In parallel, as the quality gate does (one database per worker)
asgard test_check
```

`asgard test` sets `HTM_ENV=test` and `HTM_DATABASE__URL=postgresql://$USER@localhost:5432/htm_test` (warning if it overrides a URL that names another database) and runs the files with `bundle exec ruby -Ilib:test`. Minitest prints its standard summary, `N runs, N assertions, 0 failures, 0 errors, N skips`.

`asgard test_check` runs the suite with `parallel_tests`, one process per worker (`PARALLEL_TEST_PROCESSORS`, else the CPU count capped at 8). Worker 1 uses `htm_test`; worker N uses `htmN_test` (the test helper sets `HTM_SERVICE__NAME=htmN` from `TEST_ENV_NUMBER`). With `HTM_SERVICE__NAME` set, its name takes the place of `htm` (`acme_test`, `acmeN_test`), so two checkouts can run the suite at the same time, each on its own databases. `test_check` creates or migrates the worker databases before it runs; `asgard test_dbs` does that on its own.

### Test Database

Create the test database once:

```bash
HTM_ENV=test bundle exec htm db create
HTM_ENV=test bundle exec htm db setup

# Start it over
HTM_ENV=test bundle exec htm db reset
```

`test/test_helper.rb` sets `HTM_ENV=test` before loading HTM and aborts when `HTM_DATABASE__URL` names a database without `_test` in it, so the suite cannot touch a development or production database.

### Run Specific Test File

```bash
# Through asgard
asgard test test/embedding_service_test.rb

# Or directly
bundle exec ruby -Ilib:test test/embedding_service_test.rb
```

### Run Specific Test Method

```bash
# Run a single test method
asgard test test/working_memory_test.rb -n test_add_node

# Run tests matching a pattern
asgard test test/integration_test.rb -n /embedding/
```

### Run Tests with Verbose Output

```bash
# Verbose output for the whole suite
asgard test_verbose

# Or for one file
asgard test_verbose test/working_memory_test.rb
```

### Run Tests with Debugging

```bash
# Run with the Ruby debugger
bundle exec ruby -Ilib:test -r debug test/working_memory_test.rb
```

## Test Structure and Organization

### Test File Layout

![Test Directory Structure](../assets/images/test-directory-structure.svg)

### Test File Template

Every test file follows this structure:

```ruby
# frozen_string_literal: true

require "test_helper"

class MyFeatureTest < Minitest::Test
  def setup
    # Runs before each test
    # Initialize test data, mocks, etc.
  end

  def teardown
    # Runs after each test
    # Clean up test data
  end

  def test_something_works
    # Arrange: Set up test data
    input = "test value"

    # Act: Execute the code being tested
    result = MyClass.some_method(input)

    # Assert: Verify the results
    assert_equal "expected", result
  end

  def test_handles_edge_case
    # Test edge cases and error conditions
    assert_raises(ArgumentError) do
      MyClass.some_method(nil)
    end
  end
end
```

### Test Helper Configuration

`test/test_helper.rb` provides the shared setup every test file loads with `require "test_helper"`:

- Starts SimpleCov (branch coverage; report in `coverage/index.html`)
- Sets `HTM_ENV=test`, and for a `parallel_tests` worker the `htmN` service name and `htmN_test` database
- Refuses to run when `HTM_DATABASE__URL` does not contain `_test`
- Requires `htm` and `minitest/autorun`
- Defines the helpers below and calls `configure_htm_with_mocks`

| Helper | What it does |
|--------|--------------|
| `configure_htm_with_mocks(dimensions: 768)` | Configures HTM with the `:inline` job backend, a deterministic embedding generator, tag and proposition extractors that return `[]`, proposition extraction off, and a Tiktoken token counter |
| `reset_htm_configuration` | `HTM.reset_configuration!`, then `configure_htm_with_mocks` |
| `database_available?` | Whether HTM can connect to its configured (test) database |
| `skip_without_database` | Skip the test unless `database_available?` |
| `lms_available?` | Whether an LM Studio server answers at `/v1/models` |
| `MockEmbeddingService` | A stand-in embedding service with deterministic vectors and an LRU cache |

## Writing Tests

### Unit Test Example

Testing a class in isolation:

```ruby
class WorkingMemoryTest < Minitest::Test
  def setup
    @memory = HTM::WorkingMemory.new(max_tokens: 1000)
  end

  def test_add_counts_tokens
    @memory.add(1, "Hello, world!", token_count: 4)

    assert_equal 4, @memory.token_count
    assert_equal 1, @memory.node_count
  end

  def test_has_space_respects_the_budget
    refute @memory.has_space?(1001)
  end
end
```

### Integration Test Example

Testing with real database:

```ruby
class DatabaseIntegrationTest < Minitest::Test
  def setup
    skip_without_database
    return if skipped?

    configure_htm_with_mocks
    @htm = HTM.new(
      robot_name: "Test Robot",
      working_memory_size: 128_000
    )
  end

  def teardown
    return unless @node_id

    # Clean up test data
    @htm.forget(@node_id, soft: false, confirm: :confirmed) rescue nil
  end

  def test_remembers_and_retrieves_node
    # Add a node
    @node_id = @htm.remember("Test memory content", tags: ["test"])

    assert_instance_of Integer, @node_id

    # Retrieve it
    node = @htm.long_term_memory.retrieve(@node_id)

    refute_nil node
    assert_equal @node_id, node[:id]
    assert_includes node[:content], "Test memory"
  end
end
```

### Testing with Mocks and Stubs

The test helper replaces every LLM call, so tests set the generators they need on `HTM.configuration` and restore them afterwards:

```ruby
class EmbeddingServiceTest < Minitest::Test
  def setup
    HTM::EmbeddingService.reset_circuit_breaker!
    @original_generator = HTM.configuration.embedding_generator
  end

  def teardown
    HTM.configuration.embedding_generator = @original_generator
    HTM::EmbeddingService.reset_circuit_breaker!
  end

  def test_generate_returns_the_dimension
    HTM.configuration.embedding_generator = ->(_text) { [0.1, 0.2, 0.3] }

    result = HTM::EmbeddingService.generate("test text")

    assert_equal [0.1, 0.2, 0.3], result[:embedding]
    assert_equal 3, result[:dimension]
  end
end
```

A test that needs a real model guards itself with `skip "LM Studio not running" unless lms_available?`.

## Test Data

There is no fixture framework. Tests build their records in `setup` (or in the test) and remove them in `teardown`; input files such as sample markdown live in `test/data/`.

## Assertions Reference

### Common Assertions

Minitest provides many assertion methods:

```ruby
# Equality
assert_equal expected, actual
refute_equal unexpected, actual

# Truth/falsy
assert actual
refute actual
assert_nil value
refute_nil value

# Type checking
assert_instance_of String, value
assert_kind_of Numeric, value

# Collections
assert_includes collection, item
assert_empty collection
refute_empty collection

# Exceptions
assert_raises(ErrorClass) { code }
assert_silent { code }

# Matching
assert_match /pattern/, string
refute_match /pattern/, string

# Comparison
assert_operator 5, :>, 3
assert_in_delta 3.14, Math::PI, 0.01
```

### Custom Assertions

You can create custom assertions for HTM-specific checks:

```ruby
module HTMAssertions
  def assert_valid_embedding(embedding, dimensions: 768)
    assert_instance_of Array, embedding
    assert_equal dimensions, embedding.length
    assert embedding.all? { |v| v.is_a?(Float) }
  end

  def assert_valid_node(node)
    assert_instance_of Hash, node
    assert node.key?(:id)
    assert node.key?(:content)
    assert node.key?(:created_at)
  end
end

class MyTest < Minitest::Test
  include HTMAssertions

  def test_node_structure
    node = create_test_node
    assert_valid_node(node)
  end
end
```

## Mocking and Stubbing

### When to Mock

Mock external dependencies to:

- Speed up tests (avoid slow API calls)
- Test error conditions
- Isolate the code under test
- Test without required services

### Minitest Mocking

Minitest includes built-in mocking:

```ruby
require 'minitest/mock'

class ServiceTest < Minitest::Test
  def test_calls_external_api
    mock_client = Minitest::Mock.new
    mock_client.expect :call, "response", ["arg"]

    service = MyService.new(client: mock_client)
    result = service.process

    assert_equal "response", result
    mock_client.verify  # Ensures expectations were met
  end
end
```

### Stubbing Methods

Temporarily replace method implementations:

```ruby
class NetworkTest < Minitest::Test
  def test_handles_network_failure
    # Stub a method to simulate failure
    HTM::SequelConfig.stub :connected?, false do
      refute database_available?
    end
  end
end
```

## Test Coverage

### Coverage

`test/test_helper.rb` starts SimpleCov with branch coverage, filtering out `test/` and `vendor/` and grouping the report by area (Core, Long-term, Models, Jobs, Loaders, Config). Every run writes the report:

```bash
asgard test
open coverage/index.html
```

No minimum is enforced; aim to keep coverage where it is or raise it.

## Continuous Integration

`.github/workflows/tests.yml` runs on every pull request and on pushes to `main` and `develop`. It needs no model server and no secrets.

| Job | What it runs |
|-----|--------------|
| Tests | The whole suite in 4 processes, on the oldest Ruby HTM supports and the one in `.ruby-version`, with pgvector 0.7 and 0.8 on PostgreSQL 17 and 1.0 on 18. `REQUIRE_TEST_DATABASE=true` makes database tests fail, not skip, when they cannot connect |
| Quality gates | `asgard gates`: every gate of `asgard quality` except the tests. It fails when a gate fails, and when RuboCop, Reek, Flog, Flay, ArchSpec, Bundler Audit or Typos was skipped |

The gates come from the shared tasks in [MadBomber/dev](https://github.com/MadBomber/dev), which CI checks out next to HTM; `.github/ci/repo_dev.loki` stands in for the project's own `repo_dev.loki`. No lockfile is committed, so CI installs the newest gems the Gemfile allows: a release of one of them can fail a pull request that did not cause it.

`.github/workflows/benchmark.yml` compares recall on two versions of the code; see [Recall Benchmark](benchmark.md#in-ci). `deploy-github-pages.yml` publishes this site.

Locally, `asgard quality` runs every `*_check` gate in parallel (RuboCop, Reek, Flay, Flog, SCRAP, Typos, Bundler Audit, Fasterer, ERBLint, ArchSpec, exhale, jscpd and `test_check`), and `asgard build` runs `quality` before it builds the gem.

### Requirements

All pull requests must:

- Pass all tests (`asgard test`)
- Pass `asgard quality`
- Maintain or improve coverage

## Testing Best Practices

### DO: Write Clear Tests

```ruby
# Good: Clear test name and assertions
def test_working_memory_reports_no_space_beyond_its_budget
  memory = HTM::WorkingMemory.new(max_tokens: 100)
  memory.add(1, "first", token_count: 60)

  assert memory.has_space?(40)
  refute memory.has_space?(41)
end

# Bad: Unclear test
def test_space
  memory = HTM::WorkingMemory.new(max_tokens: 100)
  memory.add(1, "a", token_count: 60)
  assert memory.has_space?(40)
end
```

### DO: Test One Thing at a Time

```ruby
# Good: Each test focuses on one behavior
def test_calculates_token_count
  result = calculate_tokens("hello")
  assert result > 0
end

def test_handles_empty_string
  result = calculate_tokens("")
  assert_equal 0, result
end

# Bad: Testing multiple things
def test_token_stuff
  assert calculate_tokens("hello") > 0
  assert_equal 0, calculate_tokens("")
  assert_raises(ArgumentError) { calculate_tokens(nil) }
end
```

### DO: Use Descriptive Test Names

```ruby
# Good: Describes what is being tested
def test_recall_returns_memories_from_specified_timeframe
def test_forget_requires_confirmation_parameter
def test_remember_generates_embedding_automatically

# Bad: Vague or unclear
def test_recall
def test_forget
def test_add
```

### DO: Clean Up After Tests

```ruby
def setup
  @htm = HTM.new(robot_name: "Test")
  @test_node_ids = []
end

def teardown
  # Clean up any created nodes
  @test_node_ids.each do |node_id|
    @htm.forget(node_id, soft: false, confirm: :confirmed) rescue nil
  end
end

def test_adds_node
  @test_node_ids << @htm.remember("content #{Time.now.to_i}")
  # Test continues...
end
```

### DON'T: Rely on Test Order

```ruby
# Bad: Tests depend on each other
def test_1_creates_node
  @@shared_id = @htm.remember("shared value")
end

def test_2_retrieves_node  # Fails if test_1 doesn't run first
  node = @htm.long_term_memory.retrieve(@@shared_id)
  assert node
end

# Good: Each test is independent
def test_creates_node
  node_id = @htm.remember("test create value")
  node = @htm.long_term_memory.retrieve(node_id)
  assert node
end

def test_retrieves_node
  node_id = @htm.remember("test retrieve value")
  node = @htm.long_term_memory.retrieve(node_id)
  assert node
end
```

### DON'T: Use Sleep for Timing

```ruby
# Bad: Flaky test with arbitrary sleep
def test_async_operation
  start_operation
  sleep 2  # Hope it finishes in 2 seconds
  assert operation_complete?
end

# Good: Poll with timeout
def test_async_operation
  start_operation
  wait_until(timeout: 5) { operation_complete? }
  assert operation_complete?
end

def wait_until(timeout: 5)
  start = Time.now
  loop do
    return if yield
    raise "Timeout" if Time.now - start > timeout
    sleep 0.1
  end
end
```

### DON'T: Test Implementation Details

```ruby
# Bad: Testing internal implementation
def test_uses_specific_sql_query
  assert_match /SELECT \* FROM/, @htm.instance_variable_get(:@last_query)
end

# Good: Testing behavior/outcome
def test_retrieves_all_node_fields
  node_id = @htm.remember("value")
  node = @htm.long_term_memory.retrieve(node_id)

  assert node.key?(:id)
  assert node.key?(:content)
  assert node.key?(:created_at)
  assert node.key?(:access_count)
end
```

## Debugging Test Failures

### Run Single Test with Verbose Output

```bash
asgard test_verbose test/working_memory_test.rb -n test_specific_test
```

### Use debug_me in Tests

```ruby
require 'debug_me'

def test_something
  debug_me { [ :input, :expected ] }

  result = method_under_test(input)

  debug_me { [ :result ] }

  assert_equal expected, result
end
```

### Check Test Data

```ruby
def test_database_state
  # Add debugging to inspect state
  debug_me { [ :@htm ] }
  debug_me { "working memory: #{@htm.working_memory.node_count} nodes" }

  # Your test assertions
  assert something
end
```

### Use Ruby Debugger

```bash
# Install debugger
gem install debug

# Run test with debugger
bundle exec ruby -Ilib:test -r debug test/working_memory_test.rb

# Set breakpoints in test
def test_something
  debugger  # Execution will stop here
  result = method_under_test
  assert result
end
```

## Testing Checklist

Before submitting a pull request, ensure:

- [ ] All existing tests pass
- [ ] New features have tests
- [ ] Edge cases are tested
- [ ] Error conditions are tested
- [ ] Tests are clear and well-named
- [ ] Tests are independent (no order dependency)
- [ ] Integration tests clean up test data
- [ ] No skipped tests (unless explicitly documented)
- [ ] Tests run in reasonable time (<5s for unit, <30s for integration)

## Resources

### Minitest Documentation

- **Official docs**: [https://docs.seattlerb.org/minitest/](https://docs.seattlerb.org/minitest/)
- **Minitest assertions**: [https://docs.seattlerb.org/minitest/Minitest/Assertions.html](https://docs.seattlerb.org/minitest/Minitest/Assertions.html)
- **Minitest mocking**: [https://docs.seattlerb.org/minitest/Minitest/Mock.html](https://docs.seattlerb.org/minitest/Minitest/Mock.html)

### Testing Guides

- **Ruby Testing Guide**: [https://guides.rubyonrails.org/testing.html](https://guides.rubyonrails.org/testing.html)
- **Better Specs**: [https://www.betterspecs.org/](https://www.betterspecs.org/)

## Next Steps

- **[Contributing Guide](contributing.md)**: Learn how to submit your tests
- **[Database Schema](schema.md)**: Understand what you're testing
- **[Setup Guide](setup.md)**: Get your test environment running

Happy testing! Remember: Good tests make better code.
