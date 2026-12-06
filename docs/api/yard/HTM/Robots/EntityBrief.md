# Module HTM::Robots::EntityBrief <a id="module-HTM-Robots-EntityBrief"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/robots/entity_brief.rb |

How the entity curator shows entities to its robot: one line per entity with
its type, its other spellings, how many memories mention it and the start of a
few of them.

**`@example`**
```ruby
HTM::Robots::EntityBrief.lines([12, 15])
# => "- id 12: Alice Chen (person; also: Dr. Chen; in 3 memories) e.g. \"Dr. Chen joined...\"\n..."
```

## Constants
### `SAMPLES` <a id="constant-SAMPLES"></a> <a id="SAMPLES-constant"></a>
Memories quoted for an entity, and how much of each

### `SAMPLE_LENGTH` <a id="constant-SAMPLE_LENGTH"></a> <a id="SAMPLE_LENGTH-constant"></a>
Not documented.

## Public Class Methods
### `entry(entity)` <a id="method-c-entry"></a> <a id="entry-class_method"></a>
"- id 12: Alice Chen (person; also: Dr. Chen; in 3 memories) e.g. ..."

### `lines(ids)` <a id="method-c-lines"></a> <a id="lines-class_method"></a>
- **`@param`** `ids` [Array<Integer>] the entities, listed in the order given
- **`@return`** [String] one line per entity

### `samples(entity)` <a id="method-c-samples"></a> <a id="samples-class_method"></a>
The start of a few memories that mention the entity, quoted
