# Configuration Files Example

This example demonstrates HTM's layered configuration management using the `myway_config` gem (built on `anyway_config`), with source tracing to show where each value came from.

**Source:** [`examples/02_config_file_example/`](https://github.com/madbomber/htm/tree/main/examples/02_config_file_example)

## Overview

The configuration example shows:

- Configuration source hierarchy and priority
- Source tracing: `show_config.rb` prints every setting with the source it came from (`HTM.config.to_source_trace`)
- Using `htm config` to generate config files
- Environment-specific configuration sections (`HTM_ENV`)
- Environment variable overrides with `HTM_*`
- Custom config file paths with `HTM_CONF`

## Configuration Priority

HTM loads configuration from multiple sources, merged in priority order:

| Priority | Source | Location |
|----------|--------|----------|
| 1 (lowest) | Bundled Defaults | `lib/htm/config/defaults.yml` |
| 2 | XDG User Config | `~/.config/htm/htm.yml` (also `$XDG_CONFIG_HOME/htm/htm.yml`, and `~/Library/Application Support/htm/htm.yml` on macOS) |
| 3 | Project Config | `./config/htm.yml`, or the file named by `HTM_CONF` instead |
| 4 | Environment Variables | `HTM_*` |
| 5 (highest) | Code Block | `HTM.configure { }` |

How each file is read:

- Every file (the XDG user config, the project config or an `HTM_CONF` file, and a `--config` file) applies its `defaults:` section with the current environment's section (`development:`, `test:`, ...) merged over it; a file with neither a `defaults:` nor an environment section is read as flat settings.
- `HTM_CONF` replaces `./config/htm.yml`; it does not stack on top of it.
- `./config/htm.local.yml` is listed among the sources the script prints, but HTM loads it, on top of `./config/htm.yml`, only when anyway_config's `use_local_files` setting is on. That is the case when `RAILS_ENV`, `RACK_ENV` or `ANYWAY_ENV` is `development`; otherwise the example's `config/htm.local.yml` does not show up in the trace.

## Running the Example

`show_config.rb` loads HTM directly (not through `examples_helper.rb`) and never connects to a database.

```bash
cd examples/02_config_file_example

# Basic usage
ruby show_config.rb

# Different environment
HTM_ENV=production ruby show_config.rb

# Override with environment variable
HTM_EMBEDDING__MODEL=text-embedding-mxbai-embed-large-v1 ruby show_config.rb

# Use custom config file
HTM_CONF=./custom_config.yml ruby show_config.rb

# Combine multiple overrides
HTM_CONF=./custom_config.yml HTM_ENV=test HTM_LOG_LEVEL=warn ruby show_config.rb
```

Every `htm` command also takes `-c/--config PATH` to load a configuration file.

## Generating Config Files

Use the `htm config` command to output the complete default configuration. Its output has a `defaults:` section followed by environment sections, and every config file reads that layout: change a setting under `defaults:` for all environments or under one environment's section for that one:

```bash
# Create a project config file
htm config > ./config/htm.yml

# Create a user-wide XDG config
mkdir -p ~/.config/htm
htm config > ~/.config/htm/htm.yml
```

## Example Config Files

### Project Config with Environment Sections

```yaml
# ./config/htm.yml
development:
  service:
    name: myapp            # database must be named myapp_development
  log_level: debug

production:
  service:
    name: myapp            # database must be named myapp_production
  database:
    pool_size: 25
  telemetry_enabled: true
```

Database names follow the `{service_name}_{environment}` convention, so set `service.name` rather than a free-form `database.name`.

### User Config (XDG)

```yaml
# ~/.config/htm/htm.yml
providers:
  openai:
    api_key: sk-your-actual-key

log_level: debug
```

## Environment Variables

Use double underscores (`__`) for nested values:

```bash
# Database configuration
export HTM_DATABASE__URL="postgresql://user:pass@host:5432/htm_development"
export HTM_DATABASE__POOL_SIZE=25

# Embedding configuration (models over 1,000 dimensions are rejected)
export HTM_EMBEDDING__PROVIDER=gemini
export HTM_EMBEDDING__MODEL=text-embedding-004

# Provider credentials
export HTM_PROVIDERS__OPENAI__API_KEY=sk-your-key
```

## Example Output

The `show_config.rb` script displays loaded configuration with source tracing (no XDG config, no `HTM_*` variables set):

```
HTM Configuration Example
============================================================

Environment: development

Config sources checked:
  - Bundled defaults: lib/htm/config/defaults.yml
  - XDG config: /Users/you/.config/htm/htm.yml
  - Project config: ./config/htm.yml
  - Local overrides: ./config/htm.local.yml
  - HTM_CONF override: (not set)
  - Environment variables: HTM_*

Active XDG config: (none found)

------------------------------------------------------------
Configuration with Sources:
------------------------------------------------------------


database:
  url: nil  # from: bundled_defaults
  host: "localhost"  # from: bundled_defaults
  port: 5432  # from: bundled_defaults
  name: nil  # from: bundled_defaults
  ...

embedding:
  provider: :lms  # from: bundled_defaults
  model: "text-embedding-nomic-embed-text-v1.5"  # from: bundled_defaults
...
```

A value from the XDG file shows `# from: xdg`, one from `./config/htm.yml` or an `HTM_CONF` file shows the file name, and one from an environment variable shows `# from: ENV[HTM_EMBEDDING__MODEL]`.

## Files in This Example

```
02_config_file_example/
├── README.md              # Detailed documentation
├── show_config.rb         # Demo script with source tracing
├── custom_config.yml      # Example for HTM_CONF usage
└── config/
    └── htm.local.yml      # Local overrides (not loaded at present; see above)
```

## See Also

- [Configuration Guide](../guides/configuration.md)
- [anyway_config Documentation](https://github.com/palkan/anyway_config)
