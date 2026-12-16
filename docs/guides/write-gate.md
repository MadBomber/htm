# Write Gate and Hygiene Audit

Robots and MCP clients store what they are handed: terminal output, stack traces, "ok", "done", and now and then an API key. Each stored node costs an embedding, a tag extraction and a proposition extraction, and its content is sent to the configured providers. A secret pasted into a conversation goes to each of them and then sits in the database, searchable.

The write gate examines content before it is stored. The hygiene audit finds what is already there.

Both are deterministic: patterns and arithmetic, no LLM call, no extra dependency, the same answer every time.

![The write gate on the way into memory](../assets/images/htm-write-gate-flow.svg)

## Turning it on

The gate is off by default, so nothing changes until you choose a mode.

```yaml
# config/htm.yml
write_gate:
  mode: :strict          # :off (default), :warn or :strict
  noise_threshold: 0.7   # noise score at which content is flagged
  ignore_patterns:       # regular expressions; content matching one is flagged
    - '\Aheartbeat \d+\z'
  check_files: true      # check loaded files for secrets (never for noise)
```

```bash
export HTM_WRITE_GATE__MODE=warn
```

```ruby
HTM.configure { |config| config.write_gate.mode = :strict }
```

Write the mode as a symbol or in quotes. A bare `off` is YAML for `false`; HTM reads that as off all the same.

| Mode | Flagged content |
|------|-----------------|
| `off` | The gate is not consulted. Behaviour and cost are what they were without it. |
| `warn` | Stored. One warning is logged and the node is stamped in `metadata.write_gate`. |
| `strict` | `HTM::RejectedError` is raised before anything is stored, sent to a provider or enqueued. |

Start with `warn`: it shows what `strict` would refuse, on your own content, before anything is refused. `warn` never blocks, not even a match of `ignore_patterns`.

## What is flagged

```ruby
assessment = HTM::WriteGate.assess(content)
assessment.score     # => 0.94          0.0 to 1.0
assessment.reasons   # => ["looks like a stack trace"]
assessment.secrets   # => []            labels, never the secret
assessment.signals   # => { stack_trace: 0.94 }
assessment.flagged?(0.7)
```

`assess` stores and logs nothing, whatever the mode, so it is safe to call on anything.

### Noise signals

| Signal | Fires on | How it scores |
|--------|----------|---------------|
| `terminal_output` | Shell prompts; bundler, npm, yarn, pip, cargo, apt, homebrew, docker and git progress lines; ANSI escapes; progress bars; timestamped log lines | Share of the text on such lines. Needs at least three. |
| `stack_trace` | Ruby, Python, Java, JavaScript, .NET, Go and Rust frames | Share of the text that is frames. Needs at least three. |
| `acknowledgement` | Content that is nothing but "ok", "done", "thanks", "got it", "+1"... (40 characters at most) | 1.0 |
| `dump` | 1,000 characters or more with few sentence ends or list items: minified JSON, base64, CSV | Rises from 0 at 300 characters per break to 0.9 at 1,000. |

The line signals count characters, not lines, so a paragraph of explanation above a quoted trace outweighs the trace.

### How the score is combined

- **The highest signal, not the sum.** Several weak signals never add up to a rejection. A signal below 0.3 has not fired at all.
- **Keep-words cap the score at 0.4.** Content that says "decision", "decided", "prefer", "preference", "convention", "always" or "never" is worth keeping even when it quotes a trace.
- **A secret overrides the cap.** So does a match of `ignore_patterns`. Both score 1.0.

### Secrets

Only specific, well-known shapes ship. There is no "long random string" or entropy rule, and no generic `PASSWORD=...` rule: a hash, a UUID or a base64 image would trip the first, and half of all documentation the second.

| Label | Shape |
|-------|-------|
| `aws_access_key` | `AKIA` or `ASIA` followed by 16 capitals and digits |
| `github_token` | `ghp_`, `gho_`, `ghu_`, `ghs_`, `ghr_` and 36 or more characters; `github_pat_` |
| `gitlab_token` | `glpat-` |
| `openai_api_key` | `sk-proj-`, `sk-svcacct-`, `sk-admin-`, and the two older `sk-` formats |
| `anthropic_api_key` | `sk-ant-` |
| `slack_token` | `xoxb-`, `xoxp-`, `xoxa-`, `xoxe-`, `xoxo-`, `xoxr-`, `xoxs-` |
| `stripe_secret_key` | `sk_live_`, `rk_live_` |
| `google_api_key` | `AIza` and 35 characters |
| `huggingface_token` | `hf_` and 30 or more characters |
| `npm_token` | `npm_` and 36 characters |
| `sendgrid_api_key` | `SG.` with its two dotted parts |
| `jwt` | Three dotted base64url parts, the first two starting `eyJ` |
| `private_key_block` | `-----BEGIN ... PRIVATE KEY-----` |
| `connection_string_password` | `scheme://user:password@host` in any scheme |

A connection string is not flagged when its password is a placeholder (`password`, `devpassword`, `secret`, `changeme`, `<password>`, `${DB_PASSWORD}`, `***`) or repeats the user name (`postgres:postgres`).

The list is `HTM::WriteGate::Secrets::LABELS`. A key in a format that is not on it is not found: the gate is a safeguard, not a guarantee.

**The secret itself is never repeated.** Log lines, `HTM::RejectedError` (message, `reasons`, `secrets`), the metadata stamp and audit candidates carry the label only.

### False positives

Every reason names the signal or the label that fired, so you can see which rule to blame. To loosen the noise side, raise `noise_threshold` (at 1.0 only content that is noise from end to end is flagged, with secrets and `ignore_patterns`). A caller that knows better can narrow one call:

```ruby
htm.remember(text, gate: :secrets)  # look for secrets only
htm.remember(text, gate: :none)     # this content is not examined
```

`gate:` is for trusted callers. Do not expose it to a robot.

## Remembering

```ruby
HTM.configure { |config| config.write_gate.mode = :strict }

begin
  htm.remember(bundle_install_output)
rescue HTM::RejectedError => e
  e.reasons  # => ["looks like terminal or package-manager output"]
  e.score    # => 1.0
end

htm.remember(dot_env_contents)
# HTM::RejectedError: Content was flagged by the write gate: contains a secret
# (connection_string_password); not stored

htm.remember("We decided to pin nokogiri to 1.16 because 1.17 breaks the ARM build")  # stored
```

`HTM::RejectedError` is an `HTM::ValidationError`, so code that already rescues invalid input handles a rejection too. The gate runs straight after input validation: when it raises, no node exists, no provider was called and no job was enqueued.

In `warn` mode the node is stored with:

```ruby
node.metadata["write_gate"]
# => { "score" => 1.0, "reasons" => ["contains a secret (aws_access_key)"],
#      "secrets" => ["aws_access_key"], "at" => "2026-03-04T05:06:07Z" }
```

## Loading files

A document may legitimately hold a stack trace or a terminal session, so **loaded files never go through the noise signals**.

Their chunks are sent to the same providers as any other memory, so with the gate on (`warn` or `strict`) **files are still checked for secrets**:

- `strict`: a file that holds a secret is refused whole, before any chunk is stored. The error names the file and the labels. `load_directory` reports it in that file's `:error` and carries on.
- `warn`: the file is loaded; each chunk that holds a secret is logged and stamped.
- `check_files: false` turns the check off, for document sets that contain example credentials.

## Auditing what is already stored

```ruby
report = htm.hygiene_audit
report[:scanned]     # => 12840
report[:candidates]  # => [{ node_id: 42, score: 0.96, reasons: ["looks like a stack trace"],
                     #       secrets: [], action: :remove, preview: "undefined method `name' for..." },
                     #     { node_id: 57, score: 1.0, reasons: ["contains a secret (aws_access_key)"],
                     #       secrets: ["aws_access_key"], action: :review, preview: nil }]
```

The audit is read-only. It walks the active nodes in id order, 500 per query, and reads only the columns it needs, so it never loads the table.

| Option | Default | |
|--------|---------|---|
| `threshold:` | `write_gate.noise_threshold` | Noise score a candidate needs |
| `limit:` | none | Stop after this many candidates |
| `after_id:` | 0 | Start after this node; `report[:last_id]` continues an audit that hit its limit |
| `batch_size:` | 500 | Nodes per query |
| `stamped_only:` | `false` | List only what `warn` mode stamped, from the stamp, without scoring anything again |

`action` is `:remove` for noise and `:review` for a node that holds a secret. A secret candidate has no `preview`. A file chunk is assessed for secrets only, as when it was loaded.

The audit works whatever `write_gate.mode` is, including `off`.

## Cleaning

```ruby
plan = htm.hygiene_clean(report[:candidates])                 # dry run
plan[:remove]   # what would be removed
plan[:secrets]  # never removed: for a person
plan[:skipped]  # [{ node_id:, reason: }]

done = htm.hygiene_clean(report[:candidates], confirm: :confirmed)
done[:removed]  # => [42, 44, 51]
htm.restore(42) # a removal is a soft delete
```

- **A dry run unless `confirm: :confirmed`.**
- **A node with a secret is never removed.** Removing it would hide the fact that a credential needs rotating. It comes back under `:secrets`: rotate the credential, then `htm.forget` the node yourself.
- **Every node is scored again.** The list may be old or edited, so `hygiene_clean` does not trust it: a node that is no longer active or does not score as noise is skipped with the reason. Pass `threshold:` when the audit used one.
- **Removal is `forget`'s soft delete**, so `restore` undoes it and `purge_deleted` makes it permanent.

Candidates may be node ids or the audit's hashes, with symbol or string keys (as read back from JSON).

## Command line and MCP

The `htm hygiene audit` and `htm hygiene clean` commands and the `hygiene_audit` and `hygiene_clean` MCP tools belong to the [htm-cli](https://github.com/MadBomber/htm-cli) gem and call the methods above.
