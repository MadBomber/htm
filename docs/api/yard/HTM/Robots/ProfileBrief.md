# Module HTM::Robots::ProfileBrief <a id="module-HTM-Robots-ProfileBrief"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/robots/profile_brief.rb |

How the profile keeper shows a profile to its robot: what the limits are, how
much room is left, and one line per entry with its id, kind, content and
sources.

**`@example`**
```ruby
HTM::Robots::ProfileBrief.lines(HTM::Profile.of(maria))
# => "Profile of Maria Okafor (person): 2 of 40 entries, each at most 200 characters.\n- entry 7 [IDENTITY] ..."
```

## Public Class Methods
### `entry(entry)` <a id="method-c-entry"></a> <a id="entry-class_method"></a>
"- entry 7 [IDENTITY] Maria Okafor is a structural engineer (from memories 12,
15)"

### `lines(profile)` <a id="method-c-lines"></a> <a id="lines-class_method"></a>
- **`@param`** `profile` [HTM::Profile]
- **`@return`** [String] a summary line, then one line per entry in profile order

### `sources(ids)` <a id="method-c-sources"></a> <a id="sources-class_method"></a>
"from memories 12, 15", or "no source" for an entry written by hand

### `summary(profile)` <a id="method-c-summary"></a> <a id="summary-class_method"></a>
"Profile of Maria Okafor (person): 2 of 40 entries, each at most 200
characters."
