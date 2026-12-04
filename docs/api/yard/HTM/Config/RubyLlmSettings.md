# Module HTM::Config::RubyLlmSettings <a id="module-HTM-Config-RubyLlmSettings"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/config/ruby_llm_settings.rb |

Copies a provider's settings from HTM's config into a RubyLLM configuration

**`@example`**
```ruby
RubyLLM.configure { |llm| HTM::Config::RubyLlmSettings.apply(llm, HTM.config, :openai) }
```

## Constants
### `OPTIONS` <a id="constant-OPTIONS"></a> <a id="OPTIONS-constant"></a>
provider => { RubyLLM option => HTM::Config reader (Symbol) or value builder
(Proc) }

## Public Class Methods
### `apply(llm_config, htm_config, provider)` <a id="method-c-apply"></a> <a id="apply-class_method"></a>
Set a provider's options on a RubyLLM configuration, skipping any option the
installed RubyLLM does not declare
- **`@param`** `llm_config` [RubyLLM::Configuration]
- **`@param`** `htm_config` [HTM::Config]
- **`@param`** `provider` [Symbol, String, nil]
- **`@return`** [void]

### `values(htm_config, provider)` <a id="method-c-values"></a> <a id="values-class_method"></a>
The RubyLLM options HTM has values for
- **`@param`** `htm_config` [HTM::Config]
- **`@param`** `provider` [Symbol, String, nil]
- **`@return`** [Hash{Symbol => Object}] RubyLLM option => value (unset values left out)
