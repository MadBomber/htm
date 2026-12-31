# Telemetry Demo

This example shows HTM's metrics in a live Grafana dashboard, using Homebrew-installed Prometheus and Grafana.

**Source:** [`examples/10_telemetry/demo.rb`](https://github.com/madbomber/htm/blob/main/examples/10_telemetry/demo.rb) (see also its [README](https://github.com/madbomber/htm/blob/main/examples/10_telemetry/README.md))

## Overview

The telemetry demo shows:

- Setting up Prometheus metrics collection
- Visualizing metrics in Grafana dashboards
- The metrics HTM defines (jobs, latency, cache)
- A loop of HTM operations (remember, then recall with each search strategy) feeding the dashboard

The demo does not go through HTM's OpenTelemetry instrumentation (`examples_helper.rb` turns telemetry off). It registers Prometheus metrics with the same names itself and serves them with WEBrick: search latency is measured around each `recall`, while the job, embedding/tag latency and cache numbers are simulated.

## Prerequisites

### macOS (Homebrew)

```bash
# Install Prometheus and Grafana
brew install prometheus grafana

# Install the demo's gems (its Gemfile: htm from this checkout, prometheus-client, webrick)
cd examples/10_telemetry && bundle install

# The htm_examples database (the demo loads examples_helper.rb)
asgard examples setup
```

## Running the Demo

```bash
cd examples/10_telemetry
bundle exec ruby demo.rb
```

The demo will:

1. Check that Prometheus and Grafana are installed (it exits with the `brew install` command if not) and start them with `brew services` if they are not running
2. Add an `htm-demo` scrape job for `localhost:9394` to `prometheus.yml` and restart Prometheus
3. Start a metrics server on port 9394
4. Delete the nodes a previous run stored for its robot (`Telemetry Demo Robot`)
5. Print where the dashboard JSON is, for you to import
6. Open Grafana in your browser
7. Run HTM operations in a loop until Ctrl+C

## Available Metrics

| Metric | Type | Labels | Description |
|--------|------|--------|-------------|
| `htm_jobs_total` | Counter | job, status | Job execution counts |
| `htm_embedding_latency_milliseconds` | Histogram | provider, status | Embedding generation time |
| `htm_tag_latency_milliseconds` | Histogram | provider, status | Tag extraction time |
| `htm_search_latency_milliseconds` | Histogram | strategy | Search operation time |
| `htm_cache_operations_total` | Counter | operation | Cache hit/miss counts |

These are the Prometheus names of HTM's OpenTelemetry metrics `htm.jobs`, `htm.embedding.latency`, `htm.tag.latency`, `htm.search.latency` and `htm.cache.operations`. HTM also defines `htm.entity.latency`, which the demo leaves out.

## Enabling Telemetry in Your App

### Configuration

```ruby
HTM.configure do |config|
  config.telemetry_enabled = true
end

# Or via environment variable
# HTM_TELEMETRY_ENABLED=true
```

### Required Gems

```ruby
# Add to your Gemfile
gem 'opentelemetry-sdk'
gem 'opentelemetry-metrics-sdk'
gem 'opentelemetry-exporter-otlp'  # For OTLP export
```

### OpenTelemetry Configuration

```bash
# Export to OTLP-compatible backend
export OTEL_METRICS_EXPORTER="otlp"
export OTEL_EXPORTER_OTLP_ENDPOINT="http://localhost:4318"
```

## Grafana Dashboard

The demo includes a pre-configured Grafana dashboard:

**Location:** `examples/10_telemetry/grafana/dashboards/htm-metrics.json`

### Import Dashboard

1. Open Grafana at http://localhost:3000
2. Default login: admin / admin
3. Go to Dashboards > Import
4. Upload the JSON file

### Dashboard Panels

- **Total Successful Jobs** and **Total Failed Jobs**: Job counts by outcome
- **Cache Hit Rate**: Cache effectiveness
- **LLM Job Latency (p95)**: Embedding and tag generation time
- **Search Latency by Strategy (p95)**: Vector, full-text and hybrid search
- **Jobs per Minute by Type**: Embedding and tag throughput
- **Cache Operations per Minute**: Hits and misses

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│                    HTM Application                      │
│                                                         │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐     │
│  │   remember  │  │    recall   │  │    jobs     │     │
│  └──────┬──────┘  └──────┬──────┘  └──────┬──────┘     │
│         │                │                │             │
│         └────────────────┼────────────────┘             │
│                          │                              │
│              ┌───────────▼───────────┐                  │
│              │  Telemetry Collector  │                  │
│              └───────────┬───────────┘                  │
└──────────────────────────┼──────────────────────────────┘
                           │
              ┌────────────▼────────────┐
              │   /metrics endpoint     │
              │     (port 9394)         │
              └────────────┬────────────┘
                           │
              ┌────────────▼────────────┐
              │      Prometheus         │
              │   (scrapes /metrics)    │
              └────────────┬────────────┘
                           │
              ┌────────────▼────────────┐
              │        Grafana          │
              │    (visualization)      │
              └─────────────────────────┘
```

## Compatible Backends

HTM telemetry is OTLP-compatible and works with:

### Open Source

- Jaeger
- Prometheus + Grafana
- Grafana Tempo/Mimir
- SigNoz
- Uptrace

### Commercial

- Datadog
- New Relic
- Honeycomb
- Splunk
- Dynatrace
- AWS X-Ray
- Google Cloud Trace
- Azure Monitor

## Demo Output

```
╔══════════════════════════════════════════════════════════════════╗
║         HTM Telemetry Demo - Live Grafana Visualization          ║
╚══════════════════════════════════════════════════════════════════╝

Checking Ruby dependencies...
  [OK] prometheus-client gem
  [OK] webrick gem

Loading HTM...
  [OK] HTM 0.3.0
  [OK] Environment: examples
  [OK] Database: htm_examples

Checking Homebrew services...
  prometheus: installed
  grafana: installed

Starting services...
  prometheus: already running
  grafana: already running

Configuring Prometheus to scrape demo metrics...
  [OK] htm-demo job already configured

Starting metrics server on port 9394...
  [OK] Metrics available at http://localhost:9394/metrics

Cleaning up previous demo data...
  [OK] No previous demo data found

Grafana dashboard setup...
  Dashboard JSON: examples/10_telemetry/grafana/dashboards/htm-metrics.json
  To import: Grafana > Dashboards > Import > Upload JSON

Opening Grafana...
  Default login: admin / admin

============================================================
Starting demo loop...
  Metrics: http://localhost:9394/metrics
  Grafana: http://localhost:3000
============================================================

Press Ctrl+C to stop

[10:30:15] Iteration 1
  > Remember: PostgreSQL supports vector similarity search... node 42
  > Recall (fulltext): 'database    ' -> 3 results (12ms)
  > Recall (vector  ): 'database    ' -> 3 results (45ms)
  > Recall (hybrid  ): 'database    ' -> 3 results (52ms)
  Metrics exported to Prometheus
```

## Cleanup

On Ctrl+C the demo asks whether to stop the services:

```
Stop Prometheus and Grafana services? (y/N): y
  Stopping prometheus... done
  Stopping grafana... done
  Services stopped.
```

Or stop manually:

```bash
brew services stop prometheus grafana
```

## See Also

- [Telemetry Guide](../guides/telemetry.md)
- [Observability API](../api/yard/HTM/Observability.md)
- [OpenTelemetry Ruby](https://opentelemetry.io/docs/languages/ruby/)
