#!/bin/bash
# Install claude-statusline
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SOURCE="${SCRIPT_DIR}/statusline.sh"
TARGET="$HOME/.claude/statusline.sh"
SETTINGS="$HOME/.claude/settings.json"

# Check dependencies
for cmd in jq git bc; do
    if ! command -v "$cmd" &>/dev/null; then
        echo "Error: '$cmd' is required. Install it first."
        exit 1
    fi
done

# Backup existing statusline if different
if [ -f "$TARGET" ]; then
    if ! diff -q "$SOURCE" "$TARGET" &>/dev/null; then
        BACKUP="${TARGET}.bak.$(date +%s)"
        cp "$TARGET" "$BACKUP"
        echo "Backed up existing statusline to ${BACKUP}"
    fi
fi

# Copy script
cp "$SOURCE" "$TARGET"
chmod +x "$TARGET"
echo "Installed statusline to ${TARGET}"

# Configure settings.json
if [ -f "$SETTINGS" ]; then
    CURRENT=$(jq -r '.statusLine.command // ""' "$SETTINGS" 2>/dev/null)
    if [ "$CURRENT" = "bash \"\$HOME/.claude/statusline.sh\"" ] || \
       [ "$CURRENT" = "~/.claude/statusline.sh" ] || \
       [ "$CURRENT" = "bash ~/.claude/statusline.sh" ]; then
        echo "Settings already configured."
    else
        jq '.statusLine = {"type": "command", "command": "bash \"$HOME/.claude/statusline.sh\""}' "$SETTINGS" > "${SETTINGS}.tmp" && \
        mv "${SETTINGS}.tmp" "$SETTINGS"
        echo "Updated settings.json with statusline command."
    fi
else
    echo '{"statusLine": {"type": "command", "command": "bash \"$HOME/.claude/statusline.sh\""}}' > "$SETTINGS"
    echo "Created settings.json with statusline command."
fi

echo "Done! Restart Claude Code to see your new statusline."
