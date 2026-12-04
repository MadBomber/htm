# Class Sinatra::Base <a id="class-Sinatra-Base"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/integrations/sinatra.rb |

Sinatra's base application class, reopened to add register_htm

## Public Class Methods
### `register_htm(logger: nil)` <a id="method-c-register_htm"></a> <a id="register_htm-class_method"></a>
Register HTM with Sinatra application

Automatically configures HTM for Sinatra apps:
*   Adds helpers
*   Adds middleware
*   Configures the logger (when given) and the job backend
- **`@param`** `logger` [Logger, nil] Logger for HTM; nil leaves HTM's own

**`@example`**
```ruby
class MyApp < Sinatra::Base
  set :logger, Logger.new($stdout)
  register_htm logger: logger

  post '/remember' do
    remember(params[:content])
  end
end
```
