#!/usr/bin/env bash
# Wire dynamic-island into Codex CLI.
#
# Status: PLACEHOLDER. The exact hook config path and schema for Codex CLI
# live behind the `codex:codex-cli-runtime` skill — they are not stable
# enough to hard-code here yet. This script:
#   1. Detects whether Codex CLI / codex-companion is installed.
#   2. If yes, prints the hook commands you should add manually (for now)
#      and points you at the codex skill docs.
#   3. If no, exits 0 with a friendly skip message.
#
# When the Codex hook schema stabilizes, replace the "PLACEHOLDER:" block
# below with a real config merge analogous to install-claude-hooks.sh.

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
NOTIFIER="${PROJECT_DIR}/hooks/notify-island.sh"

if [ ! -x "$NOTIFIER" ]; then
    chmod +x "$NOTIFIER"
fi

if ! command -v codex >/dev/null 2>&1 \
   && [ ! -d "$HOME/.codex" ] \
   && [ ! -d "$HOME/.config/codex" ]; then
    echo "Codex CLI not detected — skipping. (Install codex first, then re-run.)"
    exit 0
fi

cat <<EOF
==> Codex CLI detected.

PLACEHOLDER: automatic Codex-hook installation isn't wired up yet because
the Codex hook config schema is not stable. To integrate manually, point
your Codex hook configuration at:

    ${NOTIFIER} --source codex --kind <event-kind>

…where <event-kind> is one of: pretool, posttool, stop, notification,
error, prompt. (See PROTOCOL.md and hooks/notify-island.sh for the full
list and how kinds map to island Events.)

For the current location of Codex's hook config on this machine, ask
Claude Code to load the codex:codex-cli-runtime skill and check the
runtime contract — that's the canonical reference. When that stabilizes,
this script will be filled in.
EOF
