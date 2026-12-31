# frozen_string_literal: true

module Atlas
  # Serves the page, the scripts and the JSON the views ask for. Each file in
  # routes/ adds the endpoints of one view.
  class App < Sinatra::Base
    VEGA = File.join(Gem::Specification.find_by_name('vega').full_gem_path, 'vendor/assets/javascripts')

    # Scripts come from here only, and none is made from text. Vega would
    # do that; charts.js gives it an interpreter instead.
    POLICY = "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; " \
             "img-src 'self' data: blob:; font-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'"

    set :root, ROOT
    set :public_folder, File.join(ROOT, 'public')
    set :views, File.join(ROOT, 'views')
    set :server, :puma
    set :server_settings, { Threads: '2:16', Silent: true }
    set :show_exceptions, false
    set :raise_errors, false
    set :logging, false
    set :protection, reaction: :deny # a page of another site cannot make the Atlas write
    set :static_cache_control, [:no_cache]
    # Another site's name that points here (DNS rebinding) is not served, in any environment
    set :host_authorization, { permitted_hosts: test? ? [] : %w[localhost 127.0.0.1] }

    LARGEST_BODY = 256 * 1024

    before do
      headers 'Content-Security-Policy' => POLICY, 'Referrer-Policy' => 'no-referrer'
      refuse 404, 'There is nothing with that number.' if request.path_info.match?(/\d{19}/) # more than a bigint holds
    end

    helpers do
      # @return [Atlas::Dataset]
      def data = Dataset.current

      # @return [String] +value+ as JSON
      def json(value, code = 200)
        content_type :json
        status code
        JSON.generate(value)
      end

      # Ends the request with an error the page can show
      def refuse(code, message) = halt(code, { 'content-type' => 'application/json' }, JSON.generate(error: message))

      # @return [Hash{String => Object}] the request's JSON body
      def body_json
        text = request.body.read(LARGEST_BODY + 1).to_s
        refuse 413, 'The request is too long.' if text.bytesize > LARGEST_BODY

        parsed = JSON.parse(text)
        parsed.is_a?(Hash) ? parsed : refuse(400, 'The request is not a JSON object.')
      rescue JSON::ParserError
        refuse 400, 'The request is not JSON.'
      end

      # @return [Integer] the parameter, between +range+'s ends
      def integer_param(name, default, range) = Integer(params[name] || default, exception: false).to_i.clamp(range)

      # Server-sent events. The block gets a proc to send one: send.(:name, hash).
      # An error in the block becomes the event "failure".
      def events
        content_type 'text/event-stream'
        headers 'Cache-Control' => 'no-cache', 'X-Accel-Buffering' => 'no'
        stream do |out|
          send = ->(name, payload = {}) { out << "event: #{name}\ndata: #{JSON.generate(payload)}\n\n" }
          yield send
          send.call(:done)
        rescue StandardError => e
          HTM.logger.error "Atlas: #{e.class}: #{e.message}\n#{e.backtrace.first(5).join("\n")}"
          send&.call(:failure, { error: "#{e.class}: #{e.message}" })
        end
      end
    end

    get('/') { erb :index }

    get '/vendor/:file' do |file|
      halt 404 unless %w[vega.js vega-lite.js vega-embed.js vega-interpreter.js].include?(file)
      cache_control :no_cache
      send_file File.join(VEGA, file) unless file == 'vega-interpreter.js'

      # A module that imports from "vega-util", all of which vega.js has
      content_type :js
      File.read(File.join(VEGA, file)).sub(/^import (\{.*?\}) from 'vega-util';/) { "const #{Regexp.last_match(1)} = window.vega;" }
    end

    # Everything that has a name, for the palette. weight: articles it is in.
    get '/api/names' do
      json(data.topics.map { { kind: 'topic', id: it.id, name: it.name, weight: it.article_ids.size, articles: it.article_ids, note: "topic of #{it.article_ids.size}" } } +
           data.articles.map { { kind: 'article', id: it.id, name: it.title, weight: 1, note: [it.year, it.journal].compact.join(', '), also: [it.pmid, *it.authors].compact } } +
           data.entities.map { { kind: 'entity', id: it.id, name: it.name, weight: it.article_ids.size, note: it.type.tr('_', ' '), also: it.aliases } } +
           data.tags.map { { kind: 'tag', id: it.id, name: it.label, weight: it.article_ids.size, note: it.mesh ? 'MeSH' : 'tag', also: [it.name] } })
    end

    get '/api/status' do
      json(database: HTM.config.actual_database_name, read_at: data.read_at.iso8601, articles: data.articles.size,
           propositions: data.propositions.size, entities: data.entities.size, tags: data.tags.size,
           mesh_tags: data.tags.count(&:mesh), topics: data.topics.map(&:to_h))
    end

    # Reads the database again, after more articles were stored
    post('/api/reload') { json(read_at: Dataset.reload!.read_at.iso8601) }

    not_found do
      next response.body if response.media_type == 'application/json' # what refuse(404, ...) said

      request.path_info.start_with?('/api/') ? json({ error: 'There is nothing here.' }, 404) : 'Not found'
    end

    error do
      problem = env['sinatra.error']
      HTM.logger.error "Atlas: #{problem.class}: #{problem.message}\n#{problem.backtrace.first(8).join("\n")}"
      json({ error: "#{problem.class}: #{problem.message}" }, 500)
    end

    # ATLAS_ROUTES=graph,reader loads only those
    wanted = ENV['ATLAS_ROUTES']&.split(',')
    Dir[File.join(__dir__, 'routes', '*.rb')].each do |file|
      name = File.basename(file, '.rb')
      next if wanted && !wanted.include?(name)

      require file
      register Routes.const_get(name.split('_').map(&:capitalize).join)
    end
  end
end
