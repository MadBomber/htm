# frozen_string_literal: true

require_relative 'boot'
require_relative 'lib/atlas'

Atlas.prepare!
run Atlas::App
