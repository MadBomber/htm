# Module HTM::Database::Teardown <a id="module-HTM-Database-Teardown"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/database.rb |

Dropping HTM's tables, functions and views

## Public Class Methods
### `drop_all(conn)` <a id="method-c-drop_all"></a> <a id="drop_all-class_method"></a>
Drop every HTM table, then the ontology functions and views, reporting each
step; a step that fails is reported and skipped

### `drop_step(conn, statements, done, what)` <a id="method-c-drop_step"></a> <a id="drop_step-class_method"></a>
Run `statements`, then report `done`; on a PG error report "Error `what`"
