#!/usr/bin/env bash
# Wire dynamic-island into Codex CLI via ~/.codex/hooks.json.
#
# Codex CLI (≥0.130) uses a hooks.json file with the same shape as Claude
# Code's ~/.claude/settings.json "hooks" block: top-level "hooks" object,
# event-name keys (PreToolUse / PostToolUse / Stop / UserPromptSubmit /
# SessionStart / PreCompact / PostCompact / PermissionRequest), each
# mapped to an array of entries; every entry has an optional "matcher"
# regex plus a "hooks" array of command handlers.
#
# This installer merges our 3 entries (PreToolUse / PostToolUse / Stop)
# into ~/.codex/hooks.json, preserving anything else already there.
# Idempotent: re-running detects existing entries by a signature comment
# in the command string and replaces them rather than appending duplicates.

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
NOTIFIER="${PROJECT_DIR}/hooks/notify-island.sh"
SIGNATURE="# dynamic-island-bridge"

HOOKS_FILE="${CODEX_HOOKS_FILE:-$HOME/.codex/hooks.json}"
HOOKS_DIR="$(dirname "$HOOKS_FILE")"

if [ ! -x "$NOTIFIER" ]; then
    chmod +x "$NOTIFIER"
fi

if ! command -v codex >/dev/null 2>&1 \
   && [ ! -d "$HOME/.codex" ] \
   && [ ! -d "$HOME/.config/codex" ]; then
    echo "Codex CLI not detected — skipping. (Install codex first, then re-run.)"
    exit 0
fi

mkdir -p "$HOOKS_DIR"
if [ ! -f "$HOOKS_FILE" ]; then
    echo "{}" > "$HOOKS_FILE"
fi

BACKUP="${HOOKS_FILE}.bak.$(date +%Y%m%d-%H%M%S)"
cp "$HOOKS_FILE" "$BACKUP"
echo "==> Backed up $HOOKS_FILE → $BACKUP"

PRE_CMD="$NOTIFIER --source codex --kind pretool      $SIGNATURE"
POST_CMD="$NOTIFIER --source codex --kind posttool    $SIGNATURE"
STOP_CMD="$NOTIFIER --source codex --kind stop        $SIGNATURE"

merge_with_jq() {
    jq \
        --arg sig "$SIGNATURE" \
        --arg pre "$PRE_CMD" \
        --arg post "$POST_CMD" \
        --arg stop "$STOP_CMD" \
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
        ' "$HOOKS_FILE"
}

merge_with_python() {
    /usr/bin/python3 - "$HOOKS_FILE" "$SIGNATURE" \
        "$PRE_CMD" "$POST_CMD" "$STOP_CMD" <<'PY'
import json, sys
path, sig, pre, post, stop = sys.argv[1:6]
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

print(json.dumps(cfg, indent=2))
PY
}

TMP="$(mktemp)"
if command -v jq >/dev/null 2>&1; then
    merge_with_jq > "$TMP"
else
    merge_with_python > "$TMP"
fi

mv "$TMP" "$HOOKS_FILE"
echo "==> Wrote $HOOKS_FILE"
echo
echo "Installed hooks:"
echo "  PreToolUse   → notify-island.sh --source codex --kind pretool"
echo "  PostToolUse  → notify-island.sh --source codex --kind posttool"
echo "  Stop         → notify-island.sh --source codex --kind stop"
echo
echo "Start the app (open build/DynamicIsland.app) and run Codex to see the island react."
echo "Note: Codex's separate 'notify = [...]' entry in ~/.codex/config.toml is the legacy"
echo "      notification path and is left untouched — both can coexist."
