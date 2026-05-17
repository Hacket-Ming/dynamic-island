#!/bin/sh
# Vendor-neutral bridge: read a tool's hook payload from stdin, emit a
# Dynamic Island event line to the UDS.
#
# Usage:
#   notify-island.sh --source <id> --kind <event-kind> < stdin-json
#
# `--source` is any string the island will tag events with
#   (e.g. claude-code, codex, my-script).
# `--kind` maps onto the Event enum (status / notification / etc.).
#
# Exits 0 silently if the app isn't running — hooks must never block their
# host tool when the indicator is offline.

set -eu

SOCK="${DYNAMIC_ISLAND_SOCK:-$HOME/.dynamic-island/island.sock}"

if [ ! -S "$SOCK" ]; then
    exit 0
fi

SOURCE=""
KIND=""
while [ $# -gt 0 ]; do
    case "$1" in
        --source) SOURCE="$2"; shift 2 ;;
        --kind)   KIND="$2";   shift 2 ;;
        --help|-h)
            echo "usage: $0 --source <id> --kind <kind> < stdin-json"
            exit 0
            ;;
        *) shift ;;
    esac
done

if [ -z "$SOURCE" ] || [ -z "$KIND" ]; then
    echo "notify-island.sh: --source and --kind are required" >&2
    exit 2
fi

# /usr/bin/python3 is always present on macOS — keeps this script
# dependency-free. The python heredoc translates the tool's hook payload
# (whatever schema it uses) into our wire format.
/usr/bin/python3 - "$SOURCE" "$KIND" <<'PY' | /usr/bin/nc -U "$SOCK" -w 1 2>/dev/null || true
import json, sys

source, kind = sys.argv[1], sys.argv[2]

try:
    raw = sys.stdin.read()
    payload = json.loads(raw) if raw.strip() else {}
except Exception:
    payload = {}


def status(state, message=None):
    out = {"type": "status", "source": source, "state": state}
    if message is not None:
        out["message"] = message
    return out


# kind → island Event. Extend this mapping when wiring a new event source.
kind_l = kind.lower()
if kind_l in ("pretool", "tool-start", "tool_use", "pre-tool-use"):
    msg = (
        payload.get("tool_name")
        or payload.get("tool")
        or payload.get("name")
        or "..."
    )
    out = status("working", str(msg))
elif kind_l in ("posttool", "tool-end", "post-tool-use"):
    out = status("idle")
elif kind_l in ("stop", "subagentstop", "done"):
    out = status("idle")
elif kind_l in ("error", "fail"):
    out = status("error", payload.get("message"))
elif kind_l in ("notification", "notif"):
    out = {
        "type": "notification",
        "source": source,
        "title": payload.get("title") or source,
    }
    if payload.get("message"):
        out["body"] = payload["message"]
elif kind_l in ("prompt", "ask"):
    # Caller is expected to pass a full prompt body (id, title, options) as
    # the stdin JSON. We forward it verbatim with type/source filled in.
    out = {
        "type": "prompt",
        "source": source,
        "id": payload.get("id") or str(payload.get("prompt_id") or "prompt"),
        "title": payload.get("title") or payload.get("question") or "?",
        "options": payload.get("options") or [
            {"id": "yes", "label": "Yes"},
            {"id": "no",  "label": "No"},
        ],
    }
else:
    out = status("working", kind)

sys.stdout.write(json.dumps(out) + "\n")
PY
