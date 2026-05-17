#!/usr/bin/env bash
# Wire dynamic-island into Claude Code via ~/.claude/settings.json hooks.
#
# Adds PreToolUse / PostToolUse / Stop / Notification entries that call
# hooks/notify-island.sh. Idempotent: re-running detects existing entries
# by a signature string and replaces them rather than appending duplicates.
#
# Requires `jq`. Falls back to python3 (always present on macOS) if jq
# is missing.

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
NOTIFIER="${PROJECT_DIR}/hooks/notify-island.sh"
SIGNATURE="# dynamic-island-bridge"   # marker we use to find our own entries

SETTINGS="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"
SETTINGS_DIR="$(dirname "$SETTINGS")"

if [ ! -x "$NOTIFIER" ]; then
    chmod +x "$NOTIFIER"
fi

mkdir -p "$SETTINGS_DIR"
if [ ! -f "$SETTINGS" ]; then
    echo "{}" > "$SETTINGS"
fi

BACKUP="${SETTINGS}.bak.$(date +%Y%m%d-%H%M%S)"
cp "$SETTINGS" "$BACKUP"
echo "==> Backed up $SETTINGS → $BACKUP"

PRE_CMD="$NOTIFIER --source claude-code --kind pretool      $SIGNATURE"
POST_CMD="$NOTIFIER --source claude-code --kind posttool    $SIGNATURE"
STOP_CMD="$NOTIFIER --source claude-code --kind stop        $SIGNATURE"
NOTIF_CMD="$NOTIFIER --source claude-code --kind notification $SIGNATURE"

merge_with_jq() {
    jq \
        --arg sig "$SIGNATURE" \
        --arg pre "$PRE_CMD" \
        --arg post "$POST_CMD" \
        --arg stop "$STOP_CMD" \
        --arg notif "$NOTIF_CMD" \
        '
        def stripMine(arr):
            (arr // [])
            | map(
                .hooks |= ((. // []) | map(select((.command // "") | contains($sig) | not)))
              )
            | map(select((.hooks // []) | length > 0))
            ;
        def append(arr; cmd):
            arr + [{ "hooks": [{ "type": "command", "command": cmd }] }]
            ;
        .hooks                 = (.hooks // {})
        | .hooks.PreToolUse    = append(stripMine(.hooks.PreToolUse);    $pre)
        | .hooks.PostToolUse   = append(stripMine(.hooks.PostToolUse);   $post)
        | .hooks.Stop          = append(stripMine(.hooks.Stop);          $stop)
        | .hooks.Notification  = append(stripMine(.hooks.Notification);  $notif)
        ' "$SETTINGS"
}

merge_with_python() {
    /usr/bin/python3 - "$SETTINGS" "$SIGNATURE" \
        "$PRE_CMD" "$POST_CMD" "$STOP_CMD" "$NOTIF_CMD" <<'PY'
import json, sys
path, sig, pre, post, stop, notif = sys.argv[1:7]
with open(path) as f:
    cfg = json.load(f) or {}
hooks = cfg.setdefault("hooks", {})

def install(kind, cmd):
    entries = hooks.get(kind, []) or []
    cleaned = []
    for e in entries:
        sub = [h for h in (e.get("hooks") or []) if sig not in (h.get("command") or "")]
        if sub:
            cleaned.append({**e, "hooks": sub})
    cleaned.append({"hooks": [{"type": "command", "command": cmd}]})
    hooks[kind] = cleaned

install("PreToolUse", pre)
install("PostToolUse", post)
install("Stop", stop)
install("Notification", notif)

print(json.dumps(cfg, indent=2))
PY
}

TMP="$(mktemp)"
if command -v jq >/dev/null 2>&1; then
    merge_with_jq > "$TMP"
else
    merge_with_python > "$TMP"
fi

mv "$TMP" "$SETTINGS"
echo "==> Wrote $SETTINGS"
echo
echo "Installed hooks:"
echo "  PreToolUse    → notify-island.sh --source claude-code --kind pretool"
echo "  PostToolUse   → notify-island.sh --source claude-code --kind posttool"
echo "  Stop          → notify-island.sh --source claude-code --kind stop"
echo "  Notification  → notify-island.sh --source claude-code --kind notification"
echo
echo "Start the app (open build/DynamicIsland.app) and run Claude Code to see the island react."
