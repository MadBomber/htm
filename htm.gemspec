# frozen_string_literal: true

require_relative "lib/htm/version"

Gem::Specification.new do |spec|
  spec.name = "htm"
  spec.version = HTM::VERSION
  spec.authors = ["Dewayne VanHoozer"]
  spec.email = ["dvanhoozer@gmail.com"]

  spec.summary = "Hierarchical Temporal Memory for LLM robots"
  spec.description = <<~DESC
    HTM (Hierarchical Temporal Memory) provides intelligent memory/context management for
    LLM-based applications. It implements a two-tier memory system with
    durable long-term storage (PostgreSQL) and token-limited working
    memory, enabling applications to recall context from past conversations using RAG
    (Retrieval-Augmented Generation) techniques.
  DESC
  spec.homepage = "https://github.com/madbomber/htm"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata['rubygems_mfa_required'] = 'true'

  # Specify which files should be added to the gem when it is released.
  # The gem carries the library, its migrations (db/), the examples and the
  # top-level documents. Dotfiles, the repo-root *.loki task files, the benchmark
  # harness (its data is downloaded to the git-ignored bench/data/, never committed),
  # the docs site and the tool configs are for developing htm only.
  spec.files = Dir.chdir(__dir__) do
    `git ls-files -z`.split("\x0").reject do |f|
      (File.expand_path(f) == __FILE__) ||
        f.start_with?(".") ||
        f.start_with?(*%w[
                        bin/ bench/ test/ spec/ features/ docs/ scripts/ appveyor Gemfile
                        Archspec.rb archspec_todo.yml COMMITS.md mkdocs.yml _typos.toml
                      ]) ||
        (!f.include?("/") && f.end_with?(".loki"))
    end
  end
  spec.require_paths = ["lib"]

  spec.post_install_message = <<~MESSAGE
    The htm command and its MCP server (htm mcp) are no longer part of the htm
    gem. They are now the htm-cli gem:

      gem install htm-cli --force   # --force replaces the htm command of an older htm
      gem cleanup htm               # removes the older htm versions that still carry it

    Until you do, the htm command keeps running the newest older htm you have
    installed. `htm version` prints "htm-cli X (htm Y)" once it is the new one.
  MESSAGE

  # Runtime dependencies
  spec.add_dependency "pg", ">= 1.5.0"
  spec.add_dependency "sequel", ">= 5.0"
  spec.add_dependency "sequel_pg"
  spec.add_dependency "tiktoken_ruby"
  spec.add_dependency "ruby_llm", ">= 2.2.3", "< 2.3"
  # Local and CLI-backed LLM providers (registered with RubyLLM on load)
  spec.add_dependency "ruby_llm-providers-lms", ">= 0.2.1"          # LM Studio (default provider)
  spec.add_dependency "ruby_llm-providers-apfel", ">= 0.2.1"        # Apple Foundation Models via apfel
  spec.add_dependency "ruby_llm-providers-claude_code", ">= 0.0.1"  # Claude Code CLI
  spec.add_dependency "ruby_llm-providers-codex", ">= 0.0.1"        # OpenAI Codex CLI
  spec.add_dependency "ruby_llm-providers-copilot", ">= 0.0.1"      # GitHub Copilot CLI
  spec.add_dependency "robot_lab", ">= 0.6.2"                       # background robot teams that curate memory
  spec.add_dependency "lru_redux"
  spec.add_dependency "chronic"
  spec.add_dependency "myway_config", ">= 0.1.2"
  spec.add_dependency "simple_flow"
  spec.add_dependency "async", "~> 2.0"
  spec.add_dependency "activesupport"  # For inflections (singularize/pluralize)
  spec.add_dependency "logger"  # No longer a default gem as of Ruby 4.0

  # Optional runtime dependencies for different job backends
  # - ActiveJob (bundled with Rails)
  # - Sidekiq (add to Gemfile if using :sidekiq backend)
end
