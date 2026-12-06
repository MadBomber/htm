# Development Guide

Welcome to the HTM development documentation! This guide will help you contribute to HTM, whether you're fixing bugs, adding features, or improving documentation.

## About HTM Development

HTM (Hierarchical Temporal Memory) is an open-source Ruby gem that provides intelligent memory management for LLM-based applications. The project is built with modern Ruby practices, comprehensive testing, and a focus on developer experience.

### Project Values

- **Quality First**: We prioritize correctness, performance, and maintainability
- **Test-Driven**: All features must have comprehensive test coverage
- **Documentation Matters**: Code is read more than it's written
- **Community-Driven**: We welcome contributions from everyone
- **Never Forget**: Like our memory philosophy, we preserve development history and context

## Development Documentation

This development guide is organized into several sections:

### [Setup Guide](setup.md)
Learn how to set up your development environment, clone the repository, install dependencies, configure the database, and run the test suite.

**Topics covered:**

- Cloning the repository
- Installing Ruby and dependencies
- Setting up PostgreSQL for development
- Configuring LM Studio for embeddings and tag extraction
- Running tests and examples
- Development tools and asgard tasks
- Troubleshooting common setup issues

### [Testing Guide](testing.md)
Understand HTM's testing philosophy, learn how to write tests, and discover best practices for maintaining test quality.

**Topics covered:**

- Test suite organization
- Running tests (unit, integration, all)
- Writing new tests
- Test helpers and fixtures
- Mocking and stubbing strategies
- Test coverage expectations
- CI/CD integration
- Testing best practices

### [Contributing Guide](contributing.md)
Everything you need to know about contributing code, documentation, or bug reports to HTM.

**Topics covered:**

- How to contribute (code, docs, bugs)
- Finding issues to work on
- Development workflow (fork, branch, commit, PR)
- Code style guidelines
- Commit message conventions
- Pull request process
- Code review expectations
- Documentation requirements

### [Asgard Tasks Reference](asgard-tasks.md)
Reference for the repository-only asgard tasks (defined in `.loki` files) used to develop HTM. HTM's operational commands (`db`, `enrich`, `files`, `robots`, `tags`) are `htm` subcommands; see the [Command Line reference](https://madbomber.github.io/htm-cli/).

**Topics covered:**

- Test tasks (`asgard test ...`) - the suite against `htm_test`
- Example tasks (`asgard examples ...`) - run the examples against `htm_examples`
- Documentation tasks (`asgard doc ...`) - YARD, MkDocs, database docs
- Shared development tasks - build, install, release, quality gates
- Parallel test databases (`asgard test_check`, `asgard test_dbs`)

### [Database Schema](schema.md)
Deep dive into HTM's database architecture, tables, indexes, and PostgreSQL optimization strategies.

**Topics covered:**

- Complete schema reference
- Entity-Relationship diagrams
- Table definitions and column details
- Indexes, check constraints and the event-time trigger
- Sequel migrations

## Quick Start for Contributors

Want to jump right in? Here's the fastest path to contributing:

### 1. Set Up Your Environment

```bash
# Clone the repository
git clone https://github.com/madbomber/htm.git
cd htm

# Install dependencies
bundle install

# Configure database (see setup guide)
export HTM_DATABASE__URL="postgresql://$(whoami)@localhost:5432/htm_development"
bundle exec bin/htm db create
bundle exec bin/htm db setup

# Verify setup
bundle exec bin/htm db verify

# Create the test database
HTM_ENV=test bundle exec bin/htm db create
HTM_ENV=test bundle exec bin/htm db setup
```

### 2. Run the Tests

```bash
# Run all tests
asgard test

# Run specific test file
asgard test test/working_memory_test.rb

# Run integration tests
asgard test test/integration_test.rb

# Run every quality gate
asgard quality
```

### 3. Make Your Changes

```bash
# Create a feature branch from develop
git checkout develop
git checkout -b feature/your-feature-name

# Make your changes
# ... edit files ...

# Run tests to verify
asgard test

# Commit with a Conventional Commits message
git commit -m "feat: your feature description"
```

### 4. Submit a Pull Request

```bash
# Push to your fork
git push origin feature/your-feature-name

# Open a pull request on GitHub
# Include description of changes and any related issues
```

See the [Contributing Guide](contributing.md) for detailed instructions.

## Development Workflow

HTM follows a streamlined development workflow:

### Branch Strategy

- **`main`**: Released code; `asgard release` runs only here
- **`develop`**: Integration branch; feature branches merge here, and `develop` merges into `main` for a release
- **Feature branches**: `feature/description` for new features
- **Bug fix branches**: `fix/description` for bug fixes
- **Documentation branches**: `docs/description` for documentation updates

### Pull Request Process

1. **Fork and clone** the repository
2. **Create a branch** from `develop`
3. **Make your changes** with tests
4. **Run the test suite and quality gates** (`asgard test`, `asgard quality`) to verify
5. **Push to your fork** and create a PR
6. **Respond to review feedback** and iterate
7. **Merge** after approval

### Code Review Standards

All pull requests must:

- Pass the test suite (100% pass rate)
- Maintain or improve test coverage
- Pass `asgard quality` (RuboCop and the other gates)
- Include documentation updates
- Have clear commit messages
- Be reviewed by at least one maintainer

## Getting Help

### Documentation

- **[User Guide](../guides/getting-started.md)**: Learn how to use HTM
- **[API Reference](../api/htm.md)**: Detailed API documentation
- **[Architecture Docs](../architecture/overview.md)**: System design and architecture

### Community Resources

- **GitHub Issues**: [https://github.com/madbomber/htm/issues](https://github.com/madbomber/htm/issues)
- **GitHub Discussions**: Ask questions and share ideas
- **Architecture Decision Records**: See `.architecture/decisions/adrs/` for design decisions and rationale

### Common Questions

**Q: Where do I start if I'm new to the project?**

A: Check out issues labeled `good-first-issue` on GitHub. These are specifically chosen to be approachable for new contributors.

**Q: How do I run tests without a database?**

A: Unit tests (like `test/working_memory_test.rb`) don't require a database. Tests that do call `skip_without_database` and skip when `htm_test` is unavailable. No test needs a running LLM: `test/test_helper.rb` mocks embeddings, tags and propositions. See the [Testing Guide](testing.md) for details.

**Q: What's the preferred debugging approach?**

A: HTM uses the `debug_me` gem for debugging. See examples in the codebase and avoid using `puts` for debugging.

**Q: How do I add new database columns or tables?**

A: See the [Database Schema](schema.md) guide for migration strategies and best practices.

## Code of Conduct

HTM is committed to providing a welcoming and inclusive environment for all contributors. We expect all participants to:

- **Be respectful**: Treat everyone with respect and kindness
- **Be inclusive**: Welcome diverse perspectives and backgrounds
- **Be collaborative**: Work together toward common goals
- **Be professional**: Keep discussions focused and constructive
- **Be patient**: Remember that everyone was a beginner once

Unacceptable behavior includes harassment, discrimination, or any conduct that creates an unsafe or unwelcoming environment.

## Development Philosophy

HTM's development is guided by several key principles:

### Never Forget (But Evolve)

Just like HTM's memory philosophy, we preserve development history and context. However, we're not afraid to evolve and improve:

- Git history is sacred - no force pushes to `main` or `develop`
- Breaking changes are allowed; HTM does not keep backward compatibility
- Document breaking changes clearly in `CHANGELOG.md` and mark the commit with `!`

### Test Everything

Every feature must have comprehensive tests:

- **Unit tests**: Test individual methods in isolation
- **Integration tests**: Test full workflows with real database
- **Edge cases**: Test error conditions and boundaries
- **Performance**: Monitor memory usage and query performance

### Document as You Go

Documentation is part of the feature:

- Add inline comments for complex logic
- Update API docs for public methods
- Include examples in documentation
- Update guides when behavior changes

### Iterate and Improve

We value continuous improvement:

- Refactor for clarity and performance
- Review and update old code
- Learn from mistakes and share lessons
- Celebrate improvements, no matter how small

## Project Structure

Understanding the codebase structure:

![HTM Project Structure](../assets/images/project-structure.svg)

## Tools and Technologies

HTM is built with modern Ruby tools:

### Core Technologies

- **Ruby 4.0+**: The repository pins `4.1.0-preview1` in `.ruby-version`
- **PostgreSQL 17**: Robust relational database with pgvector and pg_trgm
- **pgvector**: Vector similarity search
- **Sequel**: ORM and migrations (`HTM::SequelConfig`, `HTM::Models::*`)
- **RubyLLM** (2.x): LLM client library for embeddings, tags and propositions
- **robot_lab**: Background memory-maintenance robot teams
- **Thor**: The `htm` command line
- **LM Studio**: Local embedding generation and tag extraction (default `:lms` provider)

### Development Tools

- **Minitest**: Testing framework
- **parallel_tests**: Parallel test runs, one database per worker
- **SimpleCov**: Code coverage (`coverage/index.html`)
- **asgard**: Task runner (`.loki` task files)
- **Bundler**: Dependency management
- **debug_me**: Debugging utility
- **MkDocs**: Documentation site
- **YARD**: API reference (`asgard doc yard`)
- **pgdd**: Database reference (`asgard doc db`)
- **RuboCop, Reek, Flay, Flog, SCRAP, Typos, Bundler Audit**: Quality gates (`asgard quality`)

### Optional Tools

- **VSCode**: Popular editor with Ruby extensions
- **Graphviz**: Needed by `asgard doc db` to draw the schema diagrams

## Next Steps

Ready to contribute? Here's where to go next:

1. **[Setup Your Environment](setup.md)**: Clone the repo and get everything running
2. **[Understand the Tests](testing.md)**: Learn how to write and run tests
3. **[Read Contributing Guidelines](contributing.md)**: Learn our workflow and standards
4. **[Explore the Schema](schema.md)**: Understand the database architecture

## Thank You

Thank you for your interest in contributing to HTM! Every contribution, whether it's code, documentation, bug reports, or ideas, helps make HTM better for everyone.

We look forward to working with you!

---

**Maintained by**: [Dewayne VanHoozer](https://github.com/madbomber)

**License**: [MIT License](https://opensource.org/licenses/MIT)
