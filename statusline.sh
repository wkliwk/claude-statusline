#!/bin/bash
# Claude Code Statusline — custom HUD combining best of claude-hud + claude-statusline
# Reads JSON from stdin (piped by Claude Code), outputs ANSI-colored status lines
set -euo pipefail

input=$(cat)

# ─── Parse stdin JSON ────────────────────────────────────────────────────────
MODEL=$(echo "$input" | jq -r '.model.display_name // "Unknown"')
DIR=$(echo "$input" | jq -r '.workspace.current_dir // ""')
COST=$(echo "$input" | jq -r '.cost.total_cost_usd // 0')
PCT=$(echo "$input" | jq -r '.context_window.used_percentage // 0' | cut -d. -f1)
TOTAL_TOKENS=$(echo "$input" | jq -r '.context_window.total_tokens // 0')
USED_TOKENS=$(echo "$input" | jq -r '.context_window.used_tokens // 0')
DURATION_MS=$(echo "$input" | jq -r '.cost.total_duration_ms // 0')
TRANSCRIPT=$(echo "$input" | jq -r '.transcript_path // ""')

# Rate limits (available in Claude Code v2.1.6+)
RL5_PCT=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty' 2>/dev/null | cut -d. -f1)
RL5_RESET=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty' 2>/dev/null)
RL7_PCT=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty' 2>/dev/null | cut -d. -f1)
RL7_RESET=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // empty' 2>/dev/null)

# ─── Colors (24-bit true color) ──────────────────────────────────────────────
C_RESET='\033[0m'
C_BOLD='\033[1m'
C_DIM='\033[2m'
C_BLUE='\033[38;2;100;149;237m'    # cornflower blue
C_CYAN='\033[38;2;80;200;200m'
C_GREEN='\033[38;2;80;200;120m'
C_YELLOW='\033[38;2;230;190;60m'
C_ORANGE='\033[38;2;230;140;50m'
C_RED='\033[38;2;230;80;80m'
C_GRAY='\033[38;2;120;120;120m'
C_WHITE='\033[38;2;200;200;200m'
C_MAGENTA='\033[38;2;180;120;220m'

# ─── Helpers ──────────────────────────────────────────────────────────────────
color_for_pct() {
    local pct=${1:-0}
    if [ "$pct" -ge 90 ]; then echo "$C_RED"
    elif [ "$pct" -ge 70 ]; then echo "$C_YELLOW"
    elif [ "$pct" -ge 50 ]; then echo "$C_ORANGE"
    else echo "$C_GREEN"; fi
}

# Progress bar with ●○ style
progress_bar() {
    local pct=${1:-0} width=${2:-10}
    local filled=$((pct * width / 100))
    [ "$filled" -gt "$width" ] && filled=$width
    local empty=$((width - filled))
    local color
    color=$(color_for_pct "$pct")
    local bar=""
    [ "$filled" -gt 0 ] && bar=$(printf "●%.0s" $(seq 1 "$filled"))
    local rest=""
    [ "$empty" -gt 0 ] && rest=$(printf "○%.0s" $(seq 1 "$empty"))
    printf '%b%s%b%s%b' "$color" "$bar" "$C_GRAY" "$rest" "$C_RESET"
}

# Format duration
format_duration() {
    local ms=${1:-0}
    local total_secs=$((ms / 1000))
    local hrs=$((total_secs / 3600))
    local mins=$(((total_secs % 3600) / 60))
    local secs=$((total_secs % 60))
    if [ "$hrs" -gt 0 ]; then
        printf '%dh%dm' "$hrs" "$mins"
    elif [ "$mins" -gt 0 ]; then
        printf '%dm%ds' "$mins" "$secs"
    else
        printf '%ds' "$secs"
    fi
}

# Format token count (e.g., 125000 → 125k)
format_tokens() {
    local t=${1:-0}
    if [ "$t" -ge 1000000 ]; then
        printf '%.1fM' "$(echo "$t / 1000000" | bc -l)"
    elif [ "$t" -ge 1000 ]; then
        printf '%dk' "$((t / 1000))"
    else
        printf '%d' "$t"
    fi
}

# Format reset time — show relative if today, otherwise date
format_reset() {
    local iso=$1
    [ -z "$iso" ] && return
    local reset_epoch now_epoch diff
    # Strip trailing Z and fractional seconds for macOS date
    local clean="${iso%%Z}"
    clean="${clean%%.*}"
    if [ "$(uname)" = "Darwin" ]; then
        # Parse as UTC, output as epoch
        reset_epoch=$(TZ=UTC date -jf "%Y-%m-%dT%H:%M:%S" "$clean" "+%s" 2>/dev/null) || return
    else
        reset_epoch=$(date -d "$iso" "+%s" 2>/dev/null) || return
    fi
    now_epoch=$(date "+%s")
    diff=$((reset_epoch - now_epoch))
    if [ "$diff" -le 0 ]; then
        printf 'now'
    elif [ "$diff" -lt 86400 ]; then
        # Show local time (24hr for compactness)
        if [ "$(uname)" = "Darwin" ]; then
            date -r "$reset_epoch" "+%H:%M" 2>/dev/null
        else
            date -d "@$reset_epoch" "+%H:%M" 2>/dev/null
        fi
    else
        # Show date
        if [ "$(uname)" = "Darwin" ]; then
            date -r "$reset_epoch" "+%b %-d" 2>/dev/null
        else
            date -d "@$reset_epoch" "+%b %-d" 2>/dev/null
        fi
    fi
}

# ─── Git info (cached for 5s) ────────────────────────────────────────────────
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/claude-statusline"
mkdir -p "$CACHE_DIR" 2>/dev/null || true
REPO_KEY=$(printf '%s' "$DIR" | tr '/ ' '__')
GIT_CACHE="${CACHE_DIR}/${REPO_KEY}"

cache_is_stale() {
    [ ! -f "$GIT_CACHE" ] && return 0
    local mtime
    if [ "$(uname)" = "Darwin" ]; then
        mtime=$(stat -f %m "$GIT_CACHE" 2>/dev/null || echo 0)
    else
        mtime=$(stat -c %Y "$GIT_CACHE" 2>/dev/null || echo 0)
    fi
    [ $(( $(date +%s) - mtime )) -gt 5 ]
}

GIT_BRANCH="" GIT_DIRTY=""
if cache_is_stale; then
    if git -C "$DIR" rev-parse --git-dir >/dev/null 2>&1; then
        _branch=$(git -C "$DIR" branch --show-current 2>/dev/null || echo "")
        _dirty=""
        [ -n "$(git -C "$DIR" status --porcelain 2>/dev/null | head -1)" ] && _dirty="*"
        printf '%s|%s\n' "$_branch" "$_dirty" > "$GIT_CACHE"
    else
        printf '|\n' > "$GIT_CACHE"
    fi
fi
IFS='|' read -r GIT_BRANCH GIT_DIRTY < "$GIT_CACHE"

# ─── Tool activity from transcript ───────────────────────────────────────────
TOOL_CACHE="${CACHE_DIR}/tools_${REPO_KEY}"
TOOL_LINE=""

tool_cache_stale() {
    [ ! -f "$TOOL_CACHE" ] && return 0
    local mtime
    if [ "$(uname)" = "Darwin" ]; then
        mtime=$(stat -f %m "$TOOL_CACHE" 2>/dev/null || echo 0)
    else
        mtime=$(stat -c %Y "$TOOL_CACHE" 2>/dev/null || echo 0)
    fi
    [ $(( $(date +%s) - mtime )) -gt 2 ]
}

if [ -n "$TRANSCRIPT" ] && [ -f "$TRANSCRIPT" ] && tool_cache_stale; then
    # Parse last 50 lines for recent tool_use blocks without matching tool_result
    TOOL_LINE=$(tail -50 "$TRANSCRIPT" 2>/dev/null | jq -rs '
        [.[] | select(.type == "assistant") | .message.content[]? |
         select(.type == "tool_use")] | last(.[]) |
        if . then
            .name + (if .input.command then " (" + (.input.command | split("\n")[0] | .[:40]) + ")"
                     elif .input.file_path then " (" + (.input.file_path | split("/") | last) + ")"
                     elif .input.pattern then " (" + .input.pattern + ")"
                     else "" end)
        else "" end
    ' 2>/dev/null || echo "")
    printf '%s' "$TOOL_LINE" > "$TOOL_CACHE"
else
    TOOL_LINE=$(cat "$TOOL_CACHE" 2>/dev/null || echo "")
fi

# ─── Separator ────────────────────────────────────────────────────────────────
SEP="${C_GRAY}│${C_RESET}"

# ─── LINE 1: Model │ Context bar % │ Project (branch*) │ Duration ─────────
DIR_NAME="${DIR##*/}"
DURATION=$(format_duration "$DURATION_MS")
CTX_COLOR=$(color_for_pct "$PCT")
TOKEN_INFO="$(format_tokens "$USED_TOKENS")/$(format_tokens "$TOTAL_TOKENS")"

LINE1="${C_BLUE}${C_BOLD}${MODEL}${C_RESET}"
LINE1+=" ${SEP} $(progress_bar "$PCT" 10) ${CTX_COLOR}${PCT}%${C_RESET} ${C_GRAY}(${TOKEN_INFO})${C_RESET}"
LINE1+=" ${SEP} ${C_CYAN}${DIR_NAME}${C_RESET}"
if [ -n "$GIT_BRANCH" ]; then
    LINE1+=" ${C_GREEN}(${GIT_BRANCH}${C_RED}${GIT_DIRTY}${C_GREEN})${C_RESET}"
fi
LINE1+=" ${SEP} ${C_GRAY}${DURATION}${C_RESET}"

# Cost (only show if > $0)
if [ "$(echo "$COST > 0" | bc 2>/dev/null)" = "1" ]; then
    COST_FMT=$(printf '$%.2f' "$COST")
    LINE1+=" ${SEP} ${C_YELLOW}${COST_FMT}${C_RESET}"
fi

echo -e "$LINE1"

# ─── LINE 2: Rate limits ─────────────────────────────────────────────────────
if [ -n "$RL5_PCT" ] || [ -n "$RL7_PCT" ]; then
    LINE2=""
    if [ -n "$RL5_PCT" ]; then
        RL5_COLOR=$(color_for_pct "$RL5_PCT")
        RL5_RESET_FMT=$(format_reset "$RL5_RESET")
        LINE2+="${C_WHITE}5hr${C_RESET} $(progress_bar "$RL5_PCT" 10) ${RL5_COLOR}${RL5_PCT}%${C_RESET}"
        [ -n "$RL5_RESET_FMT" ] && LINE2+=" ${C_GRAY}⟳ ${RL5_RESET_FMT}${C_RESET}"
    fi
    if [ -n "$RL7_PCT" ]; then
        [ -n "$LINE2" ] && LINE2+="  ${SEP}  "
        RL7_COLOR=$(color_for_pct "$RL7_PCT")
        RL7_RESET_FMT=$(format_reset "$RL7_RESET")
        LINE2+="${C_WHITE}7day${C_RESET} $(progress_bar "$RL7_PCT" 10) ${RL7_COLOR}${RL7_PCT}%${C_RESET}"
        [ -n "$RL7_RESET_FMT" ] && LINE2+=" ${C_GRAY}⟳ ${RL7_RESET_FMT}${C_RESET}"
    fi
    echo -e "$LINE2"
fi

# ─── LINE 3: Tool activity (if any) ──────────────────────────────────────────
if [ -n "$TOOL_LINE" ]; then
    echo -e "${C_MAGENTA}⚡${C_RESET} ${C_DIM}${TOOL_LINE}${C_RESET}"
fi
