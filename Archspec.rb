# frozen_string_literal: true

# The designed architecture of the htm library, checked by ArchSpec
# (`archspec check`, the ArchSpec gate of `asgard quality`).
#
# htm is layered. A layer may use the layers listed for it and nothing
# else, so a reference that reaches up or sideways fails the check:
#
#   facade            HTM itself: remember, recall, forget, entities, files
#     robots          background teams that maintain memory
#     loaders         files into memory
#     jobs            background enrichment of a new node
#     long_term_memory, working_memory
#     services        the LLM steps: embeddings, tags, propositions, entities
#     domain          memory logic over the models: time, filters, timelines
#     models          Sequel models, one per table
#     database        connection, schema, migrations
#     configuration   settings and provider setup
#     foundation      errors and helpers that know nothing of the rest
#
# `HTM.config`, `HTM.logger` and `HTM.db` are available everywhere; a
# reference to HTM itself is not a dependency on the facade.
#
# models and domain are one tier in two parts: the models' scopes call
# the domain helpers (SearchFilters, EventTime, TagTree) and the helpers
# query the models.
#
# Every file under lib/ belongs to one layer (test/archspec_test.rb
# fails otherwise): ArchSpec checks only the files a component names.
#
# When the check fails, fix the code. Change this file only when the
# design itself has changed. Violations that existed when this file was
# written are listed in archspec_todo.yml, to be removed one by one:
# `archspec check --update-todo` rewrites it, `--check-todo` fails on an
# entry that no longer applies.

todo "archspec_todo.yml"

# ── Components ─────────────────────────────────────────────────────────────

component :foundation, in: %w[
  lib/htm/errors.rb
  lib/htm/version.rb
  lib/htm/circuit_breaker.rb
  lib/htm/telemetry.rb
  lib/htm/query_cache.rb
  lib/htm/namespace.rb
  lib/htm/sql_builder.rb
  lib/htm/nearest_sql.rb
  lib/htm/metadata_match.rb
  lib/htm/reserved_tags.rb
  lib/htm/material.rb
  lib/htm/timeframe.rb
  lib/htm/timeframe_extractor.rb
  lib/htm/timeframe_extractor/**/*.rb
  lib/htm/entity_text.rb
  lib/htm/domain.rb
  lib/htm/domain/**/*.rb
  lib/htm/proposition_reply.rb
  lib/htm/tag_batch.rb
  lib/htm/enrichment_stamp.rb
  lib/htm/write_gate.rb
  lib/htm/write_gate/**/*.rb
]

component :configuration, in: %w[lib/htm/config.rb lib/htm/config/**/*.rb]

component :database, in: %w[
  lib/htm/database.rb
  lib/htm/database/**/*.rb
  lib/htm/sequel_config.rb
  lib/htm/vector_session.rb
  lib/htm/creation_lock.rb
  lib/htm/migration.rb
]

component :models, in: "lib/htm/models/**/*.rb"

component :domain, in: %w[
  lib/htm/event_time.rb
  lib/htm/clock_zone.rb
  lib/htm/epistemics.rb
  lib/htm/search_filters.rb
  lib/htm/document_key.rb
  lib/htm/entity_scope.rb
  lib/htm/tag_scope.rb
  lib/htm/node_scope.rb
  lib/htm/entity_lookup.rb
  lib/htm/profile.rb
  lib/htm/profile/**/*.rb
  lib/htm/timeline.rb
  lib/htm/tag_tree.rb
  lib/htm/tag_usage.rb
  lib/htm/hygiene.rb
  lib/htm/node_merge.rb
  lib/htm/forgetting.rb
  lib/htm/entity_agreement.rb
  lib/htm/recall_log.rb
  lib/htm/bulk_upsert.rb
  lib/htm/vocabulary.rb
  lib/htm/authority.rb
  lib/htm/authority_match.rb
  lib/htm/tag_vocabulary.rb
  lib/htm/domain_import.rb
  lib/htm/embedding_profile.rb
]

component :services, in: %w[
  lib/htm/embedding_service.rb
  lib/htm/tag_service.rb
  lib/htm/proposition_service.rb
  lib/htm/proposition_context.rb
  lib/htm/entity_service.rb
  lib/htm/entity_disambiguator.rb
  lib/htm/entity_resolver.rb
  lib/htm/entity_propagation.rb
  lib/htm/tag_propagation.rb
  lib/htm/annotators.rb
  lib/htm/annotators/**/*.rb
  lib/htm/document_annotations.rb
  lib/htm/heading_tags.rb
]

component :long_term_memory, in: %w[lib/htm/long_term_memory.rb lib/htm/long_term_memory/**/*.rb]

component :working_memory, in: %w[
  lib/htm/working_memory.rb
  lib/htm/working_memory/**/*.rb
  lib/htm/working_memory_channel.rb
]

component :jobs, in: %w[
  lib/htm/jobs/**/*.rb
  lib/htm/job_adapter.rb
  lib/htm/node_enrichment.rb
  lib/htm/near_duplicate.rb
  lib/htm/step_failures.rb
]

component :enrichment_jobs, in: "lib/htm/jobs/generate_*_job.rb"

component :loaders, in: "lib/htm/loaders/**/*.rb"

component :robots, in: %w[lib/htm/robots.rb lib/htm/robots/**/*.rb]

component :facade, in: %w[
  lib/htm.rb
  lib/htm/class_methods.rb
  lib/htm/input_validator.rb
  lib/htm/request_options.rb
  lib/htm/entity_memory.rb
  lib/htm/profile_memory.rb
  lib/htm/hygiene_memory.rb
  lib/htm/facet_memory.rb
  lib/htm/file_memory.rb
  lib/htm/knowledge_memory.rb
  lib/htm/node_view.rb
  lib/htm/startup_prompt.rb
  lib/htm/observability.rb
  lib/htm/robot_group.rb
  lib/htm/robot_group/**/*.rb
  lib/htm/workflows/**/*.rb
]

component :integrations, in: %w[lib/htm/railtie.rb lib/htm/integrations/**/*.rb]

# ── Layers: what each may use ──────────────────────────────────────────────

foundation.can_only_use :foundation, because: "foundation code knows nothing of the rest of htm"

configuration.can_only_use :foundation

database.can_only_use :foundation, :configuration, :models,
                      because: "the database layer loads the models and nothing above them"

models.can_only_use :foundation, :configuration, :database, :domain,
                    because: "a model is its table: no searching, LLM calls or jobs"

domain.can_only_use :foundation, :configuration, :database, :models

services.can_only_use :foundation, :configuration, :database, :models, :domain,
                      because: "an LLM step validates and stores its result; it does not enqueue or search"

long_term_memory.can_only_use :foundation, :configuration, :database, :models, :domain, :services

working_memory.can_only_use :foundation, :configuration, :database, :models, :domain

jobs.can_only_use :enrichment_jobs, :foundation, :configuration, :database, :models, :domain, :services, :loaders

loaders.can_only_use :foundation, :configuration, :database, :models, :domain, :services,
                     because: "a loader stores through the HTM instance it is given, which enqueues the jobs"

robots.can_only_use :foundation, :configuration, :database, :models, :domain, :services, :jobs,
                    because: "robot tools act through HTM::Robots::Actions, which are plain database operations"

# ── Boundaries ─────────────────────────────────────────────────────────────

layers = %i[
  foundation configuration database models domain services long_term_memory working_memory
  jobs loaders robots facade integrations
]

# The command line and the MCP server are the htm-cli gem, which depends
# on htm; only HTM::Robots talks to robot_lab.
htm_cli = %w[HTM::CLI HTM::MCP HTM::Admin Thor FastMcp]

layers.each do |name|
  outside = name == :robots ? htm_cli : [*htm_cli, "RobotLab"]
  public_send(name).cannot_reference_constants(
    *outside, because: "htm-cli depends on htm, not the reverse, and only HTM::Robots uses robot_lab"
  )
end

integrations.can_only_be_used_by :facade,
                                 because: "Rails and Sinatra support is optional: nothing in htm may need it"

# ── Protocols ──────────────────────────────────────────────────────────────

enrichment_jobs.must_implement :perform, scope: :class,
                                         because: "HTM::Jobs::Runner calls Job.perform(**params) on every backend"
