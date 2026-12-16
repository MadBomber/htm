# Class HTM::Models::ProfileEntry <a id="class-HTM-Models-ProfileEntry"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/models/profile_entry.rb |

ProfileEntry: one durable statement about one entity (see HTM::Profile, which
owns the rules: kinds, limits, sources).

entity_id is the entity the entry was written for. A merge never rewrites it;
readers cover the entity's whole family instead (.for_entities), which is what
keeps merges reversible.

source_node_ids are the nodes the entry came from. A soft-deleted node stays
in the list; a permanently deleted one is taken out by the
profile_entries_node_purged trigger, which also deletes an entry left with no
source.

Removal is a soft delete: the default dataset holds the entries that are part
of a profile.

## Constants
### `ID` <a id="constant-ID"></a> <a id="ID-constant"></a>
profile_entries.id, qualified so it stays unambiguous in joins

## Public Class Methods
### `source_array(ids)` <a id="method-c-source_array"></a> <a id="source_array-class_method"></a>
- **`@param`** `ids` [Array<Integer>] node ids
- **`@return`** [Sequel::Postgres::PGArray] the value source_node_ids takes: distinct, sorted

## Public Instance Methods
### `deleted?()` <a id="method-i-deleted-3F"></a> <a id="deleted?-instance_method"></a>
- **`@return`** [Boolean] whether the entry is soft-deleted

### `restore!()` <a id="method-i-restore-21"></a> <a id="restore!-instance_method"></a>
Restore a soft-deleted entry
- **`@return`** [Boolean] true

### `soft_delete!()` <a id="method-i-soft_delete-21"></a> <a id="soft_delete!-instance_method"></a>
Soft delete: the entry leaves its profile and stays stored
- **`@return`** [Boolean] true

### `source_ids()` <a id="method-i-source_ids"></a> <a id="source_ids-instance_method"></a>
- **`@return`** [Array<Integer>] ids of the nodes the entry came from

### `validate()` <a id="method-i-validate"></a> <a id="validate-instance_method"></a>
Not documented.
