# Module HTM::Models::Entity::SoftDeletion <a id="module-HTM-Models-Entity-SoftDeletion"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/models/entity.rb |

Soft deletion of an entity

## Public Instance Methods
### `deleted?()` <a id="method-i-deleted-3F"></a> <a id="deleted?-instance_method"></a>
- **`@return`** [Boolean] whether the entity is soft-deleted

### `restore!()` <a id="method-i-restore-21"></a> <a id="restore!-instance_method"></a>
Restore a soft-deleted entity
- **`@return`** [Boolean] true

### `soft_delete!()` <a id="method-i-soft_delete-21"></a> <a id="soft_delete!-instance_method"></a>
Soft delete: the entity leaves every lookup, its mentions stay stored
- **`@return`** [Boolean] true
