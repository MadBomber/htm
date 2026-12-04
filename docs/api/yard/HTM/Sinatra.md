# Module HTM::Sinatra <a id="module-HTM-Sinatra"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/integrations/sinatra.rb |

Sinatra helpers for HTM integration

Provides convenient helper methods for using HTM in Sinatra applications.

**@example Basic usage**
```ruby
require 'htm/integrations/sinatra'

class MyApp < Sinatra::Base
  register_htm

  before do
    init_htm(robot_name: session[:user_id] || 'guest')
  end

  post '/remember' do
    node_id = remember(params[:content])
    json status: 'ok', node_id: node_id
  end

  get '/recall' do
    memories = recall(params[:topic], limit: 10)
    json memories: memories
  end
end
```

## Public Class Methods
### `configure!(logger: nil)` <a id="method-c-configure-21"></a> <a id="configure!-class_method"></a>
Configures HTM for a Sinatra app: the app's logger when one is given, and
Sidekiq for background jobs when it is loaded (threads otherwise)
- **`@param`** `logger` [Logger, nil] Logger HTM should write to

### `connect!()` <a id="method-c-connect-21"></a> <a id="connect!-class_method"></a>
Establishes the initial connection (Sequel handles pooling automatically)

### `job_backend()` <a id="method-c-job_backend"></a> <a id="job_backend-class_method"></a>
:sidekiq when Sidekiq is loaded, :thread otherwise
