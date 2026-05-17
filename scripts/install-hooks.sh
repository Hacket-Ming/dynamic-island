#!/usr/bin/env bash
# Top-level installer: detects which CLI AI tools are present and runs
# the matching sub-installer for each. Safe to re-run.
set -euo pipefail

cd "$(dirname "$0")"

echo "==> dynamic-island hook installer"
echo

did_install=0

if command -v claude >/dev/null 2>&1 || [ -d "$HOME/.claude" ]; then
    echo "→ Claude Code detected. Installing Claude hooks..."
    ./install-claude-hooks.sh
    did_install=1
    echo
else
    echo "→ Claude Code not detected. Skipping."
    echo
fi

if command -v codex >/dev/null 2>&1 \
   || [ -d "$HOME/.codex" ] \
   || [ -d "$HOME/.config/codex" ]; then
    echo "→ Codex CLI detected. Installing Codex hooks..."
    ./install-codex-hooks.sh
    did_install=1
    echo
else
    echo "→ Codex CLI not detected. Skipping."
    echo
fi

if [ "$did_install" -eq 0 ]; then
    echo "No supported tools were detected. The island app still runs and"
    echo "accepts events on its socket — see PROTOCOL.md for the wire format"
    echo "if you want to push events from a custom script."
fi
