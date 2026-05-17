# Dynamic Island wire protocol

Vendor-neutral spec for pushing status / notifications / interactive prompts
to the Dynamic Island macOS app, and for receiving the user's responses to
prompts. Any tool, script, or language that can write to a Unix domain
socket can integrate — there is nothing Claude-Code-specific in here.

## Transport

- **Socket**: `$HOME/.dynamic-island/island.sock`
  (override with `DYNAMIC_ISLAND_SOCK` env var if you need to relocate it).
- **Type**: `AF_UNIX`, `SOCK_STREAM`.
- **Framing**: one JSON object per message, terminated by a single newline
  (`\n`, byte `0x0A`).
- **Direction**:
  - Sender → app: `Event` messages on any line.
  - App → sender: `Response` messages on the same connection that sent the
    triggering `Event` (used only to answer prompts).
- **Size limit**: 8 KB per line. Larger payloads are dropped and the
  connection closed.

The app accepts many concurrent connections. A single connection may send
any number of events and may stay open as long as the sender wants.
Connections are closed by the app only on protocol violation or peer
disconnect.

## Events (sender → app)

All events carry a `type` discriminator and a `source` string. `source` is
arbitrary — it appears as a single-letter, color-coded badge on the island
and is used to route prompt responses back to the originating connection.
Recommended values: `"claude-code"`, `"codex"`, your script's name, etc.

### `status`

Updates the "what is `<source>` currently doing" indicator. Replaces any
previous status for the same source.

```json
{
  "type":    "status",
  "source":  "my-tool",
  "state":   "working",
  "message": "Reading files"
}
```

| Field | Required | Type | Notes |
|---|---|---|---|
| `state` | yes | `"idle" \| "working" \| "error"` | `idle` collapses the island back to its small pill (for this source). |
| `message` | no | string | Short label; clipped at ~280pt. |

### `notification`

Transient pop-out card. Auto-collapses after `ttlMs` (default 3000).

```json
{
  "type":   "notification",
  "source": "my-tool",
  "title":  "Build failed",
  "body":   "TypeError in src/app.ts:42",
  "ttlMs":  4000
}
```

| Field | Required | Type | Notes |
|---|---|---|---|
| `title` | yes | string | One-line headline. |
| `body` | no | string | Up to two lines. |
| `ttlMs` | no | integer | Auto-dismiss timeout in milliseconds. |

### `prompt`

Sticky interactive card with option buttons. The island displays it until
the user clicks an option or sends a matching `dismiss` event. The app
sends a `Response` message back over the same connection that delivered
the `prompt`.

```json
{
  "type":   "prompt",
  "source": "my-tool",
  "id":     "approve-edit-42",
  "title":  "Apply edit to src/main.py?",
  "options": [
    { "id": "yes", "label": "Apply" },
    { "id": "no",  "label": "Skip"  }
  ]
}
```

| Field | Required | Type | Notes |
|---|---|---|---|
| `id` | yes | string | Echoed in the response; must be unique per (source, prompt). |
| `title` | yes | string | The question/headline. |
| `options` | yes | `[{id,label}]` | Two or three options work best visually. |

### `dismiss`

Cancel something currently displayed.

```json
{ "type": "dismiss", "source": "my-tool", "id": "approve-edit-42" }
```

- `id` set → dismiss the prompt with that id (must match `source` if also given).
- `id` omitted, `source` set → clear that source's status.
- Both omitted → dismiss any current notification.

## Responses (app → sender)

The app emits one `Response` line back to the connection that delivered
the `prompt`.

### `promptResponse`

```json
{
  "type":   "promptResponse",
  "source": "my-tool",
  "id":     "approve-edit-42",
  "choice": "yes"
}
```

`choice` is the `id` of the option the user clicked.

### `promptCancelled`

Emitted when the user clicks the small × button (or the prompt is dismissed
by a matching `dismiss` event before any option is chosen).

```json
{ "type": "promptCancelled", "source": "my-tool", "id": "approve-edit-42" }
```

## Minimal smoke test

App must be running.

```sh
# Status
echo '{"type":"status","source":"smoketest","state":"working","message":"hello"}' \
  | nc -U ~/.dynamic-island/island.sock

# Notification
echo '{"type":"notification","source":"smoketest","title":"Build done"}' \
  | nc -U ~/.dynamic-island/island.sock

# Prompt + read response (keep stdin open until response arrives)
( echo '{"type":"prompt","source":"smoketest","id":"t1","title":"Go?","options":[{"id":"y","label":"Yes"},{"id":"n","label":"No"}]}'
  cat
) | nc -U ~/.dynamic-island/island.sock
```

## Design notes

- The `source` field is the *only* per-tool customization the app does —
  it's used as a deterministic-hash color + the initial-letter badge.
  Adding a new event source requires no Swift changes.
- Multiple sources active simultaneously: the displayed `working` state is
  the most recently-updated non-idle source. Prompts always win over
  status. Notifications take over briefly, then defer back to the
  underlying status.
- The socket file's parent directory is created with `0700` perms and the
  socket itself is `chmod 0600` — only the owning user can write to it.
  There is no authentication beyond filesystem permissions.
