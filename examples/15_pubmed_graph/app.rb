#!/usr/bin/env ruby
# frozen_string_literal: true

# PubMed Atlas - explore everything in htm_pubmed in the browser
#
# A Sinatra application on HTM and robot_lab. It draws the memory that
# ../14_pubmed_rss filled: a force-directed graph of all of it, a knowledge
# graph of its entities, charts, HTM's searches side by side, and a crew of
# robots that answers questions from it with citations.
#
# Prerequisites:
#   The htm_pubmed database: asgard examples pubmed
#   For questions and vector search: LM Studio with the models of the qwen
#   setup (ruby examples/00_lms_setup.rb --models qwen)
#
# Run via:
#   asgard examples pubmed_atlas
#   ruby examples/15_pubmed_graph/app.rb [--port N]
#
# README.md describes the views; DECISIONS.md says why it is built this way.

require_relative 'boot'
require_relative 'lib/atlas'

if $PROGRAM_NAME == __FILE__
  $stdout.sync = true
  port = (ARGV[ARGV.index('--port') + 1] if ARGV.include?('--port')) || ENV.fetch('ATLAS_PORT', '4715')
  Atlas.prepare!
  puts "\n  PubMed Atlas on http://127.0.0.1:#{port}  (#{HTM.config.actual_database_name}; Ctrl-C stops it)\n\n"
  Atlas::App.run!(port: Integer(port), bind: '127.0.0.1')
end
