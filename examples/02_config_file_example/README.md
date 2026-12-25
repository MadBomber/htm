# HTM Configuration Example

This example demonstrates how HTM uses the `myway_config` gem (built on `anyway_config`) for flexible, layered configuration management.

## Configuration Sources (Priority Order)

HTM loads configuration from multiple sources, merged in order from lowest to highest priority:

| Priority | Source | Location | Description |
|----------|--------|----------|-------------|
| 1 | Bundled Defaults | `lib/htm/config/defaults.yml` | Ships with the gem, defines schema |
| 2 | XDG User Config | `~/.config/htm/htm.yml` | User-wide settings |
| 3 | Project Config | `./config/htm.yml`, or the file named by `HTM_CONF` instead | Project-specific settings |
| 4 | Local Overrides | `./config/htm.local.yml` | Local dev settings (gitignored); loaded only when anyway_config's `use_local_files` is on (see below) |
| 5 | Environment Variables | `HTM_*` | Runtime overrides |
| 6 | Code Block | `HTM.configure { }` | Programmatic configuration |

Higher priority sources override values from lower priority sources.

## Generating a Config File

> **Tip:** Use the `htm config` command to output the complete default configuration to STDOUT. Redirect it to any location with any filename:
>
> ```bash
> # Create a project config file
> htm config > ./config/htm.yml
>
> # Create a local overrides file
> htm config > ./config/htm.local.yml
>
> # Create a user-wide XDG config
> mkdir -p ~/.config/htm
> htm config > ~/.config/htm/htm.yml
>
> # Create a custom config for HTM_CONF
> htm config > /path/to/my_custom_config.yml
> ```
>
> This gives you a complete, documented template with all available settings that you can customize for your needs.

## Standard Config File Locations

### 1. Bundled Defaults (`lib/htm/config/defaults.yml`)

The gem ships with a defaults file that defines the complete configuration schema and sensible defaults. This is always loaded first.

### 2. XDG User Config (`~/.config/htm/htm.yml`)

User-wide configuration following the [XDG Base Directory Specification](https://specifications.freedesktop.org/basedir-spec/basedir-spec-latest.html). On macOS, also checks `~/Library/Application Support/htm/htm.yml`.

```yaml
# ~/.config/htm/htm.yml
embedding:
  provider: gemini
  model: text-embedding-004   # 768 dimensions; HTM allows at most 1,000

providers:
  gemini:
    api_key: your-gemini-api-key
```

### 3. Project Config (`./config/htm.yml`)

Project-specific configuration. Supports environment-specific sections:

```yaml
# ./config/htm.yml
defaults:
  service:
    name: myapp   # database names must be {service}_{environment}
  database:
    host: localhost
    port: 5432

development:
  database:
    name: myapp_development

production:
  database:
    name: myapp_production
    pool_size: 25
```

### 4. Local Overrides (`./config/htm.local.yml`)

Developer-specific overrides, typically added to `.gitignore`. HTM loads this file only when anyway_config's `use_local_files` setting is on, which is the case when `RAILS_ENV`, `RACK_ENV` or `ANYWAY_ENV` is `development`:

```yaml
# ./config/htm.local.yml
database:
  name: htm_development   # {service}_{environment}

log_level: debug
```

## Using HTM_CONF for Custom Config Files

The `HTM_CONF` environment variable lets you specify any YAML file path. The file replaces `./config/htm.yml`; it does not stack on top of it:

```bash
# Relative path
HTM_CONF=./custom_config.yml ruby show_config.rb

# Absolute path
HTM_CONF=/etc/htm/production.yml ruby show_config.rb

# A file for one environment (HTM_ENV must be development, test, production, examples or bench)
HTM_CONF=./config/production.yml HTM_ENV=production ruby show_config.rb
```

An `HTM_CONF` file is read like every config file: a `defaults:` section with the current environment's section merged over it, or flat settings when it has neither (as `custom_config.yml` does).

This is useful for:
- Testing different configurations
- CI/CD pipelines with config files in non-standard locations
- Docker deployments with mounted config files

## Environment Variables

Environment variables use double underscores (`__`) for nested values:

```bash
# Database configuration
export HTM_DATABASE__URL="postgresql://user:pass@host:5432/dbname"
export HTM_DATABASE__POOL_SIZE=25

# Embedding configuration
export HTM_EMBEDDING__PROVIDER=gemini
export HTM_EMBEDDING__MODEL=text-embedding-004
export HTM_EMBEDDING__DIMENSIONS=768

# Provider credentials
export HTM_PROVIDERS__GEMINI__API_KEY=your-gemini-key
export HTM_PROVIDERS__LMS__URL=http://localhost:1234/v1

# General settings
export HTM_LOG_LEVEL=debug
export HTM_TELEMETRY_ENABLED=true
```

## Code-Level Configuration

The highest priority configuration is done programmatically:

```ruby
require 'htm'

HTM.configure do |config|
  # Database
  config.database.host = 'localhost'
  config.database.name = 'htm_development'   # {service}_{environment}

  # Embedding provider
  config.embedding.provider = :gemini
  config.embedding.model = 'text-embedding-004'
  config.embedding.dimensions = 768

  # Tag extraction
  config.tag.provider = :anthropic
  config.tag.model = 'claude-3-haiku-20240307'

  # Provider credentials
  config.providers.gemini.api_key = ENV['GEMINI_API_KEY']

  # General settings
  config.log_level = :debug
  config.telemetry_enabled = false

  # Custom callables
  config.logger = Logger.new($stdout)
end
```

## Environment Selection

HTM detects the environment using these variables (in order):

1. `HTM_ENV`
2. `RAILS_ENV`
3. `RACK_ENV`
4. Defaults to `development`

```bash
HTM_ENV=production ruby show_config.rb
HTM_ENV=test ruby show_config.rb
```

## Running the Example

```bash
cd examples/02_config_file_example

# Basic usage
ruby show_config.rb

# Also load ./config/htm.local.yml
RACK_ENV=development ruby show_config.rb

# Different environment
HTM_ENV=production ruby show_config.rb

# Override with environment variable
HTM_EMBEDDING__MODEL=text-embedding-mxbai-embed-large-v1 ruby show_config.rb

# Use custom config file
HTM_CONF=./custom_config.yml ruby show_config.rb

# Combine multiple overrides
HTM_CONF=./custom_config.yml HTM_ENV=test HTM_LOG_LEVEL=warn ruby show_config.rb
```

## Example Output

The `show_config.rb` script displays the loaded configuration with source tracing:

```
HTM Configuration Example
============================================================

Environment: development

Config sources checked:
  - Bundled defaults: lib/htm/config/defaults.yml
  - XDG config: ~/.config/htm/htm.yml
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

## Files in This Example

```
02_config_file_example/
├── README.md              # This file
├── show_config.rb         # Demo script with source tracing
├── custom_config.yml      # Example for HTM_CONF usage
└── config/
    └── htm.local.yml      # Local overrides (loaded with RACK_ENV=development)
```

## See Also

- [myway_config documentation](https://github.com/madbomber/myway_config)
- [anyway_config documentation](https://github.com/palkan/anyway_config)
- [HTM Configuration Guide](../../docs/guides/configuration.md)
- [HTM README](../../README.md)
