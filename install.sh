#!/bin/bash
# Install / Uninstall claude-statusline
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET_DIR="$HOME/.claude"
TARGET="${TARGET_DIR}/statusline.sh"
PACE_TARGET="${TARGET_DIR}/statusline-pace.py"
CONFIG_SRC="${SCRIPT_DIR}/statusline-config.json"
CONFIG_TARGET="${TARGET_DIR}/statusline-config.json"
SETTINGS="${TARGET_DIR}/settings.json"

usage() {
    echo "Usage: bash install.sh [--uninstall]"
    echo ""
    echo "  install (default)   Copy statusline + config, configure settings.json"
    echo "  --uninstall         Remove statusline and restore settings.json"
    exit 0
}

# ─── Uninstall ────────────────────────────────────────────────────────────────
if [ "${1:-}" = "--uninstall" ]; then
    if [ -f "$TARGET" ]; then
        rm "$TARGET"
        echo "Removed $TARGET"
    fi
    if [ -f "$CONFIG_TARGET" ]; then
        rm "$CONFIG_TARGET"
        echo "Removed $CONFIG_TARGET"
    fi
    if [ -f "$PACE_TARGET" ]; then
        rm "$PACE_TARGET"
        echo "Removed $PACE_TARGET"
    fi
    # Remove statusLine from settings.json
    if [ -f "$SETTINGS" ]; then
        jq 'del(.statusLine)' "$SETTINGS" > "${SETTINGS}.tmp" && mv "${SETTINGS}.tmp" "$SETTINGS"
        echo "Removed statusLine from settings.json"
    fi
    # Restore backup if exists
    LATEST_BAK=$(ls -t "${TARGET}.bak."* 2>/dev/null | head -1)
    if [ -n "$LATEST_BAK" ]; then
        echo "Backup available: $LATEST_BAK"
        echo "  To restore: cp '$LATEST_BAK' '$TARGET'"
    fi
    echo "Uninstalled. Restart Claude Code."
    exit 0
fi

[ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ] && usage

# ─── Check dependencies ──────────────────────────────────────────────────────
MISSING=""
for cmd in jq git bc; do
    if ! command -v "$cmd" &>/dev/null; then
        MISSING+="  - $cmd"$'\n'
    fi
done
if [ -n "$MISSING" ]; then
    echo "Missing required dependencies:"
    echo "$MISSING"
    if [ "$(uname)" = "Darwin" ]; then
        echo "Install with: brew install jq git bc"
    else
        echo "Install with: sudo apt install jq git bc"
    fi
    exit 1
fi

# ─── Ensure ~/.claude exists ─────────────────────────────────────────────────
mkdir -p "$TARGET_DIR"

# ─── Backup existing statusline if different ─────────────────────────────────
if [ -f "$TARGET" ]; then
    if ! diff -q "${SCRIPT_DIR}/statusline.sh" "$TARGET" &>/dev/null; then
        BACKUP="${TARGET}.bak.$(date +%s)"
        cp "$TARGET" "$BACKUP"
        echo "Backed up existing statusline to $BACKUP"
    fi
fi

# ─── Copy statusline script ──────────────────────────────────────────────────
cp "${SCRIPT_DIR}/statusline.sh" "$TARGET"
chmod +x "$TARGET"
echo "Installed statusline.sh to $TARGET"

# ─── Copy pace helper (optional: without python3 the bars stay plain) ────────
if command -v python3 &>/dev/null; then
    cp "${SCRIPT_DIR}/pace.py" "$PACE_TARGET"
    chmod +x "$PACE_TARGET"
    echo "Installed pace helper to $PACE_TARGET"
else
    echo "python3 not found: skipping pace helper (bars stay plain)"
fi

# ─── Copy config (only if not already present — preserve user edits) ─────────
if [ ! -f "$CONFIG_TARGET" ]; then
    cp "$CONFIG_SRC" "$CONFIG_TARGET"
    echo "Installed default config to $CONFIG_TARGET"
else
    echo "Config already exists at $CONFIG_TARGET (preserved)"
fi

# ─── Configure settings.json ─────────────────────────────────────────────────
EXPECTED_CMD='bash "$HOME/.claude/statusline.sh"'
if [ -f "$SETTINGS" ]; then
    CURRENT=$(jq -r '.statusLine.command // ""' "$SETTINGS" 2>/dev/null)
    if [ "$CURRENT" = "$EXPECTED_CMD" ] || \
       [ "$CURRENT" = "~/.claude/statusline.sh" ] || \
       [ "$CURRENT" = "bash ~/.claude/statusline.sh" ]; then
        echo "Settings already configured."
    else
        jq --arg cmd "$EXPECTED_CMD" '.statusLine = {"type": "command", "command": $cmd}' "$SETTINGS" > "${SETTINGS}.tmp" && \
        mv "${SETTINGS}.tmp" "$SETTINGS"
        echo "Updated settings.json with statusline command."
    fi
else
    jq -n --arg cmd "$EXPECTED_CMD" '{"statusLine": {"type": "command", "command": $cmd}}' > "$SETTINGS"
    echo "Created settings.json with statusline command."
fi

# ─── Summary ──────────────────────────────────────────────────────────────────
echo ""
echo "Installed! Restart Claude Code to see your statusline."
echo ""
echo "Files:"
echo "  $TARGET                  (statusline script)"
echo "  $PACE_TARGET     (pace markers and pace line)"
echo "  $CONFIG_TARGET     (toggle lines on/off)"
echo ""
echo "To uninstall: bash install.sh --uninstall"
