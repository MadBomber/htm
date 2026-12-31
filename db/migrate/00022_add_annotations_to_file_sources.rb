# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# What an annotation service knows about a file, kept so that the service is
# asked once per file (HTM::DocumentAnnotations). NULL until one is asked.
class AddAnnotationsToFileSources < HTM::Migration
  def up
    alter_table(:file_sources) { add_column :annotations, :jsonb }
    text = 'Annotations fetched for the file, by annotator: the document id asked about and what came back'
    run "COMMENT ON COLUMN file_sources.annotations IS #{db.literal(text)}"
  end

  def down
    alter_table(:file_sources) { drop_column :annotations }
  end
end
