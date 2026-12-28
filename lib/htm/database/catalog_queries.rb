# frozen_string_literal: true

class HTM
  class Database
    # The SQL with which Catalog reads PostgreSQL's catalogs. RELATIONS and
    # OBJECTS take the name of a schema through format, as a quoted literal.
    module Queries
      # The schema a query reads; format fills in its name as a literal
      IN_SCHEMA = "(SELECT oid FROM pg_namespace WHERE nspname = %<schema>s)"

      # @return [String] SQL: the object is not part of a PostgreSQL extension
      def self.not_a_member(catalog, oid)
        "NOT EXISTS (SELECT 1 FROM pg_depend m WHERE m.classid = '#{catalog}'::regclass AND m.objid = #{oid} AND m.deptype = 'e')"
      end

      # Tables, views and free-standing sequences of a schema
      RELATIONS = <<~SQL.freeze
        SELECT c.*,
               CASE c.relkind WHEN 'v' THEN 'view' WHEN 'm' THEN 'materialized view'
                              WHEN 'S' THEN 'sequence' WHEN 'f' THEN 'foreign table' ELSE 'table' END AS kind
        FROM pg_class c
        WHERE c.relnamespace = #{IN_SCHEMA} AND c.relkind IN ('r', 'p', 'v', 'm', 'S', 'f')
          AND #{not_a_member('pg_class', 'c.oid')}
          AND NOT (c.relkind = 'S' AND EXISTS (
            SELECT 1 FROM pg_depend d
            WHERE d.classid = 'pg_class'::regclass AND d.objid = c.oid AND d.deptype IN ('a', 'i')))
      SQL

      # The parameters of the pg_sequence row s
      SEQUENCE = <<~SQL
        concat_ws(' ', format_type(s.seqtypid, NULL), 'START', s.seqstart, 'INCREMENT', s.seqincrement,
                  'MIN', s.seqmin, 'MAX', s.seqmax, 'CACHE', s.seqcache, CASE WHEN s.seqcycle THEN 'CYCLE' END)
      SQL

      # One row per thing found in a schema: the object it belongs to (kind,
      # name), what it is (item, empty for the object itself) and its definition
      OBJECTS = <<~SQL.freeze
        WITH rel AS (#{RELATIONS})
        SELECT kind, relname::text AS name, '' AS item,
               concat_ws(' ', array_to_string(reloptions, ', '),
                         CASE relpersistence WHEN 'u' THEN 'UNLOGGED' END,
                         CASE WHEN relrowsecurity THEN 'ROW SECURITY' END,
                         CASE WHEN relforcerowsecurity THEN 'FORCED' END,
                         CASE WHEN relkind IN ('v', 'm') THEN pg_get_viewdef(rel.oid) END,
                         CASE WHEN relkind = 'S' THEN #{SEQUENCE} END) AS definition
        FROM rel LEFT JOIN pg_sequence s ON s.seqrelid = rel.oid
        UNION ALL
        SELECT kind, relname, 'column ' || a.attname,
               concat_ws(' ', format_type(a.atttypid, a.atttypmod),
                         CASE WHEN a.attcollation <> t.typcollation THEN 'COLLATE ' || a.attcollation::regcollation END,
                         CASE WHEN a.attnotnull THEN 'NOT NULL' END,
                         CASE WHEN a.attgenerated <> '' THEN 'GENERATED' END,
                         CASE a.attidentity WHEN 'a' THEN 'IDENTITY ALWAYS' WHEN 'd' THEN 'IDENTITY BY DEFAULT' END,
                         'DEFAULT ' || pg_get_expr(ad.adbin, ad.adrelid))
        FROM rel JOIN pg_attribute a ON a.attrelid = rel.oid JOIN pg_type t ON t.oid = a.atttypid
        LEFT JOIN pg_attrdef ad ON ad.adrelid = a.attrelid AND ad.adnum = a.attnum
        WHERE a.attnum > 0 AND NOT a.attisdropped AND relkind IN ('r', 'p', 'f')
        UNION ALL
        SELECT kind, rel.relname, 'sequence ' || sc.relname, #{SEQUENCE}
        FROM rel JOIN pg_depend d ON d.refclassid = 'pg_class'::regclass AND d.refobjid = rel.oid
                                 AND d.classid = 'pg_class'::regclass AND d.deptype IN ('a', 'i')
        JOIN pg_sequence s ON s.seqrelid = d.objid JOIN pg_class sc ON sc.oid = d.objid
        UNION ALL
        SELECT kind, relname, 'child ' || i.inhrelid::regclass, ''
        FROM rel JOIN pg_inherits i ON i.inhparent = rel.oid
        UNION ALL
        SELECT kind, relname, 'parent ' || i.inhparent::regclass, ''
        FROM rel JOIN pg_inherits i ON i.inhrelid = rel.oid
        UNION ALL
        SELECT kind, rel.relname, 'index ' || ic.relname, pg_get_indexdef(i.indexrelid)
        FROM rel JOIN pg_index i ON i.indrelid = rel.oid JOIN pg_class ic ON ic.oid = i.indexrelid
        UNION ALL
        SELECT kind, relname, 'constraint ' || conname, pg_get_constraintdef(co.oid)
        FROM rel JOIN pg_constraint co ON co.conrelid = rel.oid AND co.contype <> 'n'
        UNION ALL
        SELECT kind, relname, 'trigger ' || tgname,
               pg_get_triggerdef(t.oid) || CASE t.tgenabled WHEN 'O' THEN '' WHEN 'D' THEN ' DISABLED' ELSE ' ' || t.tgenabled::text END
        FROM rel JOIN pg_trigger t ON t.tgrelid = rel.oid AND NOT t.tgisinternal
        UNION ALL
        SELECT kind, relname, 'rule ' || rulename,
               pg_get_ruledef(r.oid) || CASE r.ev_enabled WHEN 'O' THEN '' WHEN 'D' THEN ' DISABLED' ELSE ' ' || r.ev_enabled::text END
        FROM rel JOIN pg_rewrite r ON r.ev_class = rel.oid AND r.rulename <> '_RETURN'
        UNION ALL
        SELECT kind, relname, 'policy ' || polname,
               concat_ws(' ', CASE WHEN polpermissive THEN 'PERMISSIVE' ELSE 'RESTRICTIVE' END, 'FOR', polcmd,
                         'TO', (SELECT string_agg(CASE r WHEN 0 THEN 'public' ELSE pg_get_userbyid(r) END, ', ') FROM unnest(polroles) r),
                         'USING ' || pg_get_expr(polqual, polrelid), 'CHECK ' || pg_get_expr(polwithcheck, polrelid))
        FROM rel JOIN pg_policy p ON p.polrelid = rel.oid
        UNION ALL
        SELECT kind, relname, 'statistics ' || stxname, pg_get_statisticsobjdef(s.oid)
        FROM rel JOIN pg_statistic_ext s ON s.stxrelid = rel.oid
        UNION ALL
        SELECT 'function', p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')', '',
               CASE WHEN p.prokind = 'a' THEN 'aggregate ' || pg_get_function_result(p.oid) ELSE pg_get_functiondef(p.oid) END
        FROM pg_proc p
        WHERE p.pronamespace = #{IN_SCHEMA} AND #{not_a_member('pg_proc', 'p.oid')}
        UNION ALL
        SELECT 'type', t.typname, '',
               concat_ws(' ', CASE WHEN t.typbasetype <> 0 THEN format_type(t.typbasetype, t.typtypmod) END,
                         CASE WHEN t.typnotnull THEN 'NOT NULL' END, 'DEFAULT ' || t.typdefault,
                         (SELECT string_agg(e.enumlabel, ', ' ORDER BY e.enumsortorder) FROM pg_enum e WHERE e.enumtypid = t.oid),
                         (SELECT string_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod), ', ' ORDER BY a.attnum)
                          FROM pg_attribute a WHERE a.attrelid = t.typrelid AND a.attnum > 0 AND NOT a.attisdropped),
                         (SELECT string_agg(pg_get_constraintdef(co.oid), ' ' ORDER BY co.conname)
                          FROM pg_constraint co WHERE co.contypid = t.oid AND co.contype <> 'n'),
                         (SELECT format_type(r.rngsubtype, NULL) FROM pg_range r WHERE r.rngtypid = t.oid))
        FROM pg_type t LEFT JOIN pg_class tc ON tc.oid = t.typrelid
        WHERE t.typnamespace = #{IN_SCHEMA} AND (t.typrelid = 0 OR tc.relkind = 'c') AND t.typcategory <> 'A'
          AND #{not_a_member('pg_type', 't.oid')}
        UNION ALL
        SELECT o.type, o.identity, '', ''
        FROM pg_depend d, pg_identify_object(d.classid, d.objid, 0) o
        WHERE d.refclassid = 'pg_namespace'::regclass AND d.refobjid = #{IN_SCHEMA}
          AND d.classid IN ('pg_collation'::regclass, 'pg_conversion'::regclass, 'pg_operator'::regclass,
                            'pg_opclass'::regclass, 'pg_opfamily'::regclass, 'pg_ts_config'::regclass,
                            'pg_ts_dict'::regclass, 'pg_ts_parser'::regclass, 'pg_ts_template'::regclass)
          AND NOT EXISTS (SELECT 1 FROM pg_depend m WHERE m.classid = d.classid AND m.objid = d.objid AND m.deptype = 'e')
      SQL

      # Every schema but PostgreSQL's own
      SCHEMAS = <<~SQL.freeze
        SELECT n.nspname::text AS name FROM pg_namespace n
        WHERE n.nspname !~ '^pg_' AND n.nspname <> 'information_schema' AND #{not_a_member('pg_namespace', 'n.oid')}
        ORDER BY 1
      SQL
    end
  end
end
