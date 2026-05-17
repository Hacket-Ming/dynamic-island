# CLAUDE.md

Developer / AI-agent notes for the **dynamic-island** project. User-facing
install & usage docs are in `README.md` (CN-primary). The wire protocol
lives in `PROTOCOL.md`. This file captures what's non-obvious when
*changing* the code.

## What this is

macOS overlay that emulates an iOS-style Dynamic Island under the
MacBook notch. Displays the current work status of CLI AI tools (Claude
Code, Codex CLI, ...) and surfaces interactive prompts. Vendor-neutral
by design: any tool that writes line-JSON to a Unix domain socket can be
a source.

Stack: Swift 5.9 + AppKit + SwiftUI (via `NSHostingView`) + Network
framework. Targets macOS 13+. Zero external SPM packages.

## Source layout

```
dynamic-island/
├── Package.swift                  SPM config, swift-tools-version:5.9
├── PROTOCOL.md                    wire spec — keep tool-agnostic
├── Sources/DynamicIsland/
│   ├── Protocol.swift             Codable Event / Response; WireConstants
│   ├── SocketServer.swift         NWListener .unix; per-conn receive loop
│   ├── IslandState.swift          @MainActor ObservableObject; per-source
│   │                              status; collapse/auto-dismiss timers
│   ├── IslandView.swift           SwiftUI capsule: idle/working/notif/prompt
│   ├── IslandPanel.swift          NSPanel + notch-relative positioning
│   ├── Preferences.swift          UserDefaults-backed ObservableObject
│   ├── StatusMenu.swift           NSStatusItem + menu (the only persistent
│   │                              affordance, since LSUIElement hides Dock)
│   ├── AppDelegate.swift          wires panel ↔ state ↔ socket; auto-hide
│   └── main.swift                 NSApplication entry; .accessory policy
├── scripts/
│   ├── build-app.sh               release build → .app bundle → ad-hoc sign
│   ├── install-hooks.sh           top-level (detects tools, dispatches)
│   ├── install-claude-hooks.sh    jq/python merge into ~/.claude/settings.json
│   └── install-codex-hooks.sh     jq/python merge into ~/.codex/hooks.json
└── hooks/
    └── notify-island.sh           generic --source/--kind bridge to UDS
```

## Build / run cheatsheet

```bash
swift build                       # debug, ~1s incremental
swift build -c release            # release
.build/release/DynamicIsland &    # bare binary; works but no Login-Items support

./scripts/build-app.sh            # → build/DynamicIsland.app (signed)
open build/DynamicIsland.app
```

## The wire protocol is the contract

`PROTOCOL.md` is the source of truth for what messages cross the socket.
Examples there use `"source": "my-tool"` deliberately — they MUST NOT
mention Claude or Codex. The whole point is that other tools can integrate
by reading the protocol doc and writing JSON, without ever opening Swift
files.

Adding a new event source = pick a `--source` value, call `notify-island.sh`,
done. Do not add a per-tool branch in Swift.

## Auto-hide behavior

The panel is hidden (orderOut) whenever `IslandState.display == .idle`,
shown otherwise. Three escape hatches:

- **`Preferences.alwaysVisible`** — persistent toggle in the status-bar
  menu ("始终显示岛"); when on, the panel stays visible even when idle.
  Backed by `UserDefaults.standard["alwaysVisible"]`.
- **Peek** — the "临时显示一下" menu item flips an internal `peeking`
  flag for 2.5 s so the user can confirm the app is running without
  changing the persistent preference.
- Any incoming `status(state: .working|.error)`, `notification`, or
  `prompt` event implicitly un-hides the panel via the visibility
  recompute.

The visibility recompute is wired through Combine: AppDelegate merges
`state.$display` and `prefs.$alwaysVisible`, defers to the next runloop
tick via `.receive(on: RunLoop.main)` (so @Published's willSet has
applied), and calls `updateVisibility()`. Don't bypass this with manual
`orderFront`/`orderOut` calls — they'll get clobbered on the next state
change.

## Non-obvious gotchas

**SwiftUI ↔ NSPanel resize is preference-key-driven.** `IslandView` reports
its `fixedSize()` via `SizePreferenceKey`; `AppDelegate.scheduleResize`
coalesces those reports onto a runloop tick and calls
`panel.setFrame(_:display:animate:)`. If you change `IslandView` and the
panel stops resizing, check that the new layout still emits the preference
key (i.e. ends with the `.background(GeometryReader { ... })` snippet).

**`canBecomeKey` is overridden to `true`.** Borderless panels default to
`false`, which prevents button taps. SwiftUI buttons inside the panel
won't fire unless the panel can become key. We accept the tradeoff
(slight focus-stealing on prompt show) because prompts are interactive.

**Notch geometry: `auxiliaryTopLeftArea` / `auxiliaryTopRightArea`.**
These are the only public APIs that report the notch rect. Both are nil
on non-notch Macs — fall back to `visibleFrame.maxY` (top of menu bar
exclusion zone). All positioning math lives in
`IslandPanel.anchorOrigin(width:height:on:)`.

**`NWListener` over Unix sockets** uses `NWParameters.tcp` with
`requiredLocalEndpoint = NWEndpoint.unix(path:)`. (Yes, "tcp" is the
right param-set name — it just means "stream of bytes"; the unix endpoint
overrides the network family.) `init(using:)` is the no-port constructor.

**Stale socket cleanup.** On launch, `SocketServer.unlinkIfStale()` tries
to `connect()` to the path; if that fails (ECONNREFUSED) we unlink the
stale file. If it succeeds, another instance is live and `NWListener.start`
will surface EADDRINUSE via `stateUpdateHandler`. Don't blindly `unlink`
without probing — two running instances would silently corrupt each other.

**Prompt back-routing uses ReplyHandle (weak ref).** Each `SocketServer.
ReplyHandle` holds a `weak` reference to its `NWConnection`. `IslandState`
keeps these handles in `promptReplies[id: handle]`. When the originating
hook process exits (closing its end of the socket), the connection state
goes to `.failed/.cancelled`, the weak ref nils out, and the reply silently
no-ops. There's no leak even if the user never clicks a button.

**`MainActor.assumeIsolated` in `AppDelegate.startSocket`.** We already
hop to `DispatchQueue.main` inside `SocketServer.dispatch`, so when our
callback runs we *are* on the main thread but the compiler can't see it.
The `assumeIsolated` is a safe no-op runtime assertion, not a workaround.

**Source-badge color is a deterministic hash of `source`.** Same string
always gets the same hue. Don't randomize it — users learn to recognize
"the orange one is codex".

## Tuning constants

| File | Constant | Effect |
|---|---|---|
| `IslandPanel.swift` | `topInset` (2) | Gap below notch / menu bar. |
| `IslandPanel.swift` | `minWidth`, `minHeight` | Floor for the collapsed pill. |
| `IslandView.swift` | `cornerRadius` (18) | Capsule roundness. Match macOS 14 notch (~10–14pt) or override for distinctive feel. |
| `IslandView.swift` | `.spring(response: 0.35, dampingFraction: 0.78)` | State-transition spring; lower response = snappier. |
| `Protocol.swift` | `maxMessageBytes` (8 KB) | Cap per inbound JSON line. |
| `Protocol.swift` | `defaultSocketPath` | `$HOME/.dynamic-island/island.sock`. **Do not** move under `~/.claude/`. |

## Adding a new event source

1. Decide a stable `source` string (e.g. `"my-build-tool"`).
2. Have the source push events by piping line-JSON to the socket. Easiest
   path: call `hooks/notify-island.sh --source <id> --kind <kind>`. Kinds
   recognized by the bridge today: `pretool`, `posttool`, `stop`,
   `notification`, `error`, `prompt`. Unknown kinds become a generic
   `working` status with the kind as the message.
3. If you need a domain-specific mapping (e.g. translating a CI status
   payload into an island event), either:
   - extend the kind→Event match block in `notify-island.sh` (preferred), or
   - bypass the bridge and write your own line-JSON directly to the socket.

No Swift changes required for either path.

### Tool-specific installers

- **Claude Code** (`scripts/install-claude-hooks.sh`) merges into
  `~/.claude/settings.json` under the `"hooks"` key. Events wired:
  `PreToolUse`, `PostToolUse`, `Stop`, `Notification`.
- **Codex CLI** (`scripts/install-codex-hooks.sh`) merges into
  `~/.codex/hooks.json`. Codex's hook schema (≥ 0.130) is structurally
  identical to Claude's: same event names, same `{ matcher?, hooks:
  [{type, command}] }` shape. We wire `PreToolUse`, `PostToolUse`,
  `Stop` — Codex doesn't expose a `Notification` event.
- Codex also has a legacy `notify = [...]` entry in
  `~/.codex/config.toml` (single command + arg, fires on turn-ended).
  We don't touch it; both mechanisms coexist.
- Both installers use the same signature-comment trick (`# dynamic-
  island-bridge`) to be idempotent, and the same jq/python merge logic.

## Conventions for changes

- **No SPM dependencies.** AppKit + SwiftUI + Network + Darwin only.
- **Wire protocol = backwards-compatible.** Adding a new `type` is fine;
  changing/removing existing fields is not. Bump a `PROTOCOL_VERSION` in
  `WireConstants` if we ever need to break compat.
- `swift-tools-version` is pinned at 5.9. Don't bump to 6 without auditing
  for strict-concurrency warnings — the SocketServer.receive closure
  passes data across thread boundaries and would need `Sendable` review.
- After any touch to `Info.plist` / icon / bundle layout: rerun
  `./scripts/build-app.sh` (it re-signs).
- Don't add tool-specific branches in Swift. Per-tool glue lives in
  `scripts/install-*-hooks.sh` and (optionally) `hooks/notify-island.sh`.

## See also

- `README.md` — user-facing install + usage (CN-primary).
- `PROTOCOL.md` — wire spec (the contract that keeps this vendor-neutral).
- `scripts/build-app.sh` — bundle assembly + ad-hoc signing.
- Workspace `CLAUDE.md` (`~/Codes/projects/CLAUDE.md`) — context that
  this directory is one of four unrelated subprojects.
- Sibling `cpu-monitor/` — the SPM/AppKit-scaffolding ancestor this
  project's build script and Package.swift are modeled on.
