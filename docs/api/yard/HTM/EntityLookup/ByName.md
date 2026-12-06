# Class HTM::EntityLookup::ByName <a id="class-HTM-EntityLookup-ByName"></a>

|  |  |
| --- | --- |
| **Inherits** | EntityLookup |
| **Defined in** | lib/htm/entity_lookup.rb |

The lookup for free text (a topic, a query): only names, aliases and entity
records are looked up. A number is a word there ("2024"), never an entity id.

**`@example`**
```ruby
HTM::EntityLookup::ByName.find('2024')   # => nil unless an entity is named "2024"
```
