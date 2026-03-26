#!/bin/bash
# Claude Code Statusline — custom HUD combining best of claude-hud + claude-statusline
# Reads JSON from stdin (piped by Claude Code), outputs ANSI-colored status lines
set -eo pipefail

input=$(cat)

# ─── Config: toggle lines on/off via ~/.claude/statusline-config.json ────────
# Lines: header (model/git/duration), context (tokens), stats (changes/speed),
#        rate_limits (5hr/7day), tools (current tool activity)
CONFIG_FILE="$HOME/.claude/statusline-config.json"
SHOW_HEADER=true SHOW_CONTEXT=true SHOW_STATS=true SHOW_RATE_LIMITS=true SHOW_TOOLS=true SHOW_AGENTS=true SHOW_ENV=true
if [ -f "$CONFIG_FILE" ]; then
    eval "$(jq -r '
        "SHOW_HEADER=\(if .show_header == false then "false" else "true" end)",
        "SHOW_CONTEXT=\(if .show_context == false then "false" else "true" end)",
        "SHOW_STATS=\(if .show_stats == false then "false" else "true" end)",
        "SHOW_RATE_LIMITS=\(if .show_rate_limits == false then "false" else "true" end)",
        "SHOW_TOOLS=\(if .show_tools == false then "false" else "true" end)",
        "SHOW_AGENTS=\(if .show_agents == false then "false" else "true" end)",
        "SHOW_ENV=\(if .show_env == false then "false" else "true" end)"
    ' "$CONFIG_FILE" 2>/dev/null)" || true
fi

# ─── Initialize variables with safe defaults ────────────────────────────────
MODEL="Unknown" MODEL_ID="" DIR="" PROJECT_DIR="" COST=0 DURATION_MS=0 API_DURATION_MS=0
LINES_ADDED=0 LINES_REMOVED=0 PCT=0 REMAINING_PCT=100 CTX_SIZE=0 INPUT_TOKENS=0 OUTPUT_TOKENS=0
CACHE_CREATE=0 CACHE_READ=0 TOTAL_INPUT=0 TOTAL_OUTPUT=0 EXCEEDS_200K="false" CC_VERSION="" SESSION_ID="" TRANSCRIPT=""
RL5_PCT="" RL5_RESET="" RL7_PCT="" RL7_RESET=""

# ─── Parse stdin JSON (single jq call for performance) ───────────────────────
eval "$(echo "$input" | jq -r '
    @sh "MODEL=\(.model.display_name // "Unknown")",
    @sh "MODEL_ID=\(.model.id // "")",
    @sh "DIR=\(.workspace.current_dir // "")",
    @sh "PROJECT_DIR=\(.workspace.project_dir // "")",
    @sh "COST=\(.cost.total_cost_usd // 0)",
    @sh "DURATION_MS=\(.cost.total_duration_ms // 0)",
    @sh "API_DURATION_MS=\(.cost.total_api_duration_ms // 0)",
    @sh "LINES_ADDED=\(.cost.total_lines_added // 0)",
    @sh "LINES_REMOVED=\(.cost.total_lines_removed // 0)",
    @sh "PCT=\(.context_window.used_percentage // 0)",
    @sh "REMAINING_PCT=\(.context_window.remaining_percentage // 100)",
    @sh "CTX_SIZE=\(.context_window.context_window_size // 0)",
    @sh "INPUT_TOKENS=\(.context_window.current_usage.input_tokens // 0)",
    @sh "OUTPUT_TOKENS=\(.context_window.current_usage.output_tokens // 0)",
    @sh "CACHE_CREATE=\(.context_window.current_usage.cache_creation_input_tokens // 0)",
    @sh "CACHE_READ=\(.context_window.current_usage.cache_read_input_tokens // 0)",
    @sh "TOTAL_INPUT=\(.context_window.total_input_tokens // 0)",
    @sh "TOTAL_OUTPUT=\(.context_window.total_output_tokens // 0)",
    @sh "EXCEEDS_200K=\(.exceeds_200k_tokens // false)",
    @sh "CC_VERSION=\(.version // "")",
    @sh "SESSION_ID=\(.session_id // "")",
    @sh "TRANSCRIPT=\(.transcript_path // "")"
' 2>/dev/null | tr ',' '\n')" || true

# Rate limits (available in Claude Code v2.1.6+ with API provider)
RL5_PCT=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty' 2>/dev/null | cut -d. -f1) || true
RL5_RESET=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty' 2>/dev/null) || true
RL7_PCT=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty' 2>/dev/null | cut -d. -f1) || true
RL7_RESET=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // empty' 2>/dev/null) || true

# ─── Colors (24-bit true color) ──────────────────────────────────────────────
C_RESET='\033[0m'
C_BOLD='\033[1m'
C_DIM='\033[2m'
C_BLUE='\033[38;2;100;149;237m'
C_CYAN='\033[38;2;80;200;200m'
C_GREEN='\033[38;2;80;200;120m'
C_YELLOW='\033[38;2;230;190;60m'
C_ORANGE='\033[38;2;230;140;50m'
C_RED='\033[38;2;230;80;80m'
C_GRAY='\033[38;2;120;120;120m'
C_WHITE='\033[38;2;200;200;200m'
C_MAGENTA='\033[38;2;180;120;220m'
C_PINK='\033[38;2;220;130;180m'

# ─── Helpers ──────────────────────────────────────────────────────────────────
color_for_pct() {
    local pct=${1:-0}
    if [ "$pct" -ge 90 ]; then echo "$C_RED"
    elif [ "$pct" -ge 70 ]; then echo "$C_YELLOW"
    elif [ "$pct" -ge 50 ]; then echo "$C_ORANGE"
    else echo "$C_GREEN"; fi
}

progress_bar() {
    local pct=${1:-0} width=${2:-10}
    local filled=$((pct * width / 100))
    [ "$filled" -gt "$width" ] && filled=$width
    local empty=$((width - filled))
    local color
    color=$(color_for_pct "$pct")
    local bar="" rest=""
    [ "$filled" -gt 0 ] && bar=$(printf "●%.0s" $(seq 1 "$filled"))
    [ "$empty" -gt 0 ] && rest=$(printf "○%.0s" $(seq 1 "$empty"))
    printf '%b%s%b%s%b' "$color" "$bar" "$C_GRAY" "$rest" "$C_RESET"
}

format_duration() {
    local ms=${1:-0}
    local total_secs=$((ms / 1000))
    local hrs=$((total_secs / 3600))
    local mins=$(((total_secs % 3600) / 60))
    local secs=$((total_secs % 60))
    if [ "$hrs" -gt 0 ]; then printf '%dh%dm' "$hrs" "$mins"
    elif [ "$mins" -gt 0 ]; then printf '%dm%ds' "$mins" "$secs"
    else printf '%ds' "$secs"; fi
}

format_tokens() {
    local t=${1:-0}
    if [ "$t" -ge 1000000 ]; then
        printf '%.1fM' "$(echo "$t / 1000000" | bc -l)"
    elif [ "$t" -ge 1000 ]; then
        printf '%.1fk' "$(echo "$t / 1000" | bc -l)"
    else
        printf '%d' "$t"
    fi
}

format_tokens_short() {
    local t=${1:-0}
    if [ "$t" -ge 1000000 ]; then
        printf '%.0fM' "$(echo "$t / 1000000" | bc -l)"
    elif [ "$t" -ge 1000 ]; then
        printf '%dk' "$((t / 1000))"
    else
        printf '%d' "$t"
    fi
}

format_reset() {
    local iso=$1
    [ -z "$iso" ] && return
    local reset_epoch now_epoch diff
    local clean="${iso%%Z}"
    clean="${clean%%.*}"
    if [ "$(uname)" = "Darwin" ]; then
        reset_epoch=$(TZ=UTC date -jf "%Y-%m-%dT%H:%M:%S" "$clean" "+%s" 2>/dev/null) || return
    else
        reset_epoch=$(date -d "$iso" "+%s" 2>/dev/null) || return
    fi
    now_epoch=$(date "+%s")
    diff=$((reset_epoch - now_epoch))
    if [ "$diff" -le 0 ]; then
        printf 'now'
    elif [ "$diff" -lt 86400 ]; then
        if [ "$(uname)" = "Darwin" ]; then date -r "$reset_epoch" "+%H:%M" 2>/dev/null
        else date -d "@$reset_epoch" "+%H:%M" 2>/dev/null; fi
    else
        if [ "$(uname)" = "Darwin" ]; then date -r "$reset_epoch" "+%b %-d" 2>/dev/null
        else date -d "@$reset_epoch" "+%b %-d" 2>/dev/null; fi
    fi
}

# ─── Provider detection ──────────────────────────────────────────────────────
PROVIDER=""
case "$MODEL_ID" in
    *bedrock*|*anthropic.claude*) PROVIDER="Bedrock" ;;
    *vertex*) PROVIDER="Vertex" ;;
    claude-*) PROVIDER="API" ;;
    *) PROVIDER="" ;;
esac

# ─── Git info (cached for 5s) ────────────────────────────────────────────────
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/claude-statusline"
mkdir -p "$CACHE_DIR" 2>/dev/null || true
REPO_KEY=$(printf '%s' "$DIR" | tr '/ ' '__')
GIT_CACHE="${CACHE_DIR}/${REPO_KEY}"

cache_is_stale() {
    local file=$1 max_age=${2:-5}
    [ ! -f "$file" ] && return 0
    local mtime
    if [ "$(uname)" = "Darwin" ]; then
        mtime=$(stat -f %m "$file" 2>/dev/null || echo 0)
    else
        mtime=$(stat -c %Y "$file" 2>/dev/null || echo 0)
    fi
    [ $(( $(date +%s) - mtime )) -gt "$max_age" ]
}

GIT_BRANCH="" GIT_DIRTY="" GIT_AHEAD="" GIT_BEHIND=""
if [ -n "$DIR" ] && cache_is_stale "$GIT_CACHE" 5; then
    if git -C "$DIR" rev-parse --git-dir >/dev/null 2>&1; then
        _branch=$(git -C "$DIR" branch --show-current 2>/dev/null || echo "")
        _dirty=""
        [ -n "$(git -C "$DIR" status --porcelain 2>/dev/null | head -1)" ] && _dirty="*"
        _ahead=$(git -C "$DIR" rev-list --count @{upstream}..HEAD 2>/dev/null || echo "0")
        _behind=$(git -C "$DIR" rev-list --count HEAD..@{upstream} 2>/dev/null || echo "0")
        printf '%s|%s|%s|%s\n' "$_branch" "$_dirty" "$_ahead" "$_behind" > "$GIT_CACHE"
    else
        printf '|||\n' > "$GIT_CACHE"
    fi
fi
[ -f "$GIT_CACHE" ] && IFS='|' read -r GIT_BRANCH GIT_DIRTY GIT_AHEAD GIT_BEHIND < "$GIT_CACHE" || true

# ─── Tool activity from transcript ───────────────────────────────────────────
TOOL_CACHE="${CACHE_DIR}/tools_${REPO_KEY}"
TOOL_LINE=""
if [ -n "$TRANSCRIPT" ] && [ -f "$TRANSCRIPT" ] && cache_is_stale "$TOOL_CACHE" 2; then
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

# ─── Agent tracking from transcript ───────────────────────────────────────────
AGENT_CACHE="${CACHE_DIR}/agents_${REPO_KEY}"
AGENT_LINE=""
if [ "$SHOW_AGENTS" = "true" ] && [ -n "$TRANSCRIPT" ] && [ -f "$TRANSCRIPT" ] && cache_is_stale "$AGENT_CACHE" 3; then
    AGENT_LINE=$(tail -100 "$TRANSCRIPT" 2>/dev/null | jq -rs '
        # Find Agent tool_use calls and their results
        [.[] | select(.type == "assistant") | .message.content[]? |
         select(.type == "tool_use" and .name == "Agent")] as $agents |
        [.[] | select(.type == "tool") | .content[]? |
         select(.type == "tool_result")] | map(.tool_use_id) as $done_ids |
        [$agents[] | select(.id as $id | $done_ids | index($id) | not)] |
        if length > 0 then
            [.[] | .input |
                (if .description then .description else "agent" end) +
                (if .subagent_type then " [\(.subagent_type)]" else "" end)
            ] | join(", ")
        else "" end
    ' 2>/dev/null || echo "")
    printf '%s' "$AGENT_LINE" > "$AGENT_CACHE"
else
    AGENT_LINE=$(cat "$AGENT_CACHE" 2>/dev/null || echo "")
fi

# ─── Environment info (cached for 30s) ───────────────────────────────────────
ENV_CACHE="${CACHE_DIR}/env_${REPO_KEY}"
ENV_LINE=""
if [ "$SHOW_ENV" = "true" ] && cache_is_stale "$ENV_CACHE" 30; then
    # Count CLAUDE.md files
    CLAUDE_MD_COUNT=0
    [ -f "$HOME/.claude/CLAUDE.md" ] && CLAUDE_MD_COUNT=$((CLAUDE_MD_COUNT + 1))
    [ -f "$DIR/CLAUDE.md" ] && CLAUDE_MD_COUNT=$((CLAUDE_MD_COUNT + 1))
    [ -f "$PROJECT_DIR/CLAUDE.md" ] && [ "$PROJECT_DIR" != "$DIR" ] && CLAUDE_MD_COUNT=$((CLAUDE_MD_COUNT + 1))

    # Count MCP servers from settings
    MCP_COUNT=0
    for f in "$HOME/.claude/settings.json" "$HOME/.claude/settings.local.json" "$DIR/.claude/settings.json" "$DIR/.claude/settings.local.json"; do
        if [ -f "$f" ]; then
            _c=$(jq -r '.mcpServers // {} | length' "$f" 2>/dev/null || echo 0)
            MCP_COUNT=$((MCP_COUNT + _c))
        fi
    done

    # Count hooks
    HOOK_COUNT=0
    for f in "$HOME/.claude/settings.json" "$HOME/.claude/settings.local.json" "$DIR/.claude/settings.json" "$DIR/.claude/settings.local.json"; do
        if [ -f "$f" ]; then
            _c=$(jq -r '[.hooks // {} | to_entries[] | .value | length] | add // 0' "$f" 2>/dev/null || echo 0)
            HOOK_COUNT=$((HOOK_COUNT + _c))
        fi
    done

    printf '%s|%s|%s\n' "$CLAUDE_MD_COUNT" "$MCP_COUNT" "$HOOK_COUNT" > "$ENV_CACHE"
fi
if [ "$SHOW_ENV" = "true" ] && [ -f "$ENV_CACHE" ]; then
    IFS='|' read -r CLAUDE_MD_COUNT MCP_COUNT HOOK_COUNT < "$ENV_CACHE"
fi

# ─── Separator ────────────────────────────────────────────────────────────────
SEP="${C_GRAY}│${C_RESET}"

# ─── LINE 1: Model + Provider │ Project (branch) │ Duration │ Cost ───────────
DIR_NAME="${DIR##*/}"
DURATION=$(format_duration "$DURATION_MS")
CTX_COLOR=$(color_for_pct "$PCT")

if [ "$SHOW_HEADER" = "true" ]; then
    LINE1="${C_BLUE}${C_BOLD}${MODEL}${C_RESET}"
    [ -n "$PROVIDER" ] && LINE1+=" ${C_GRAY}${PROVIDER}${C_RESET}"
    LINE1+=" ${SEP} ${C_CYAN}${DIR_NAME}${C_RESET}"

    if [ -n "$GIT_BRANCH" ]; then
        GIT_EXTRA=""
        [ "${GIT_AHEAD:-0}" -gt 0 ] && GIT_EXTRA+="↑${GIT_AHEAD}"
        [ "${GIT_BEHIND:-0}" -gt 0 ] && GIT_EXTRA+="↓${GIT_BEHIND}"
        LINE1+=" ${C_GREEN}(${GIT_BRANCH}${C_RED}${GIT_DIRTY}${C_YELLOW}${GIT_EXTRA}${C_GREEN})${C_RESET}"
    fi

    LINE1+=" ${SEP} ${C_GRAY}${DURATION}${C_RESET}"

    if [ "$(echo "$COST > 0" | bc 2>/dev/null)" = "1" ]; then
        COST_FMT=$(printf '$%.2f' "$COST")
        LINE1+=" ${SEP} ${C_YELLOW}${COST_FMT}${C_RESET}"
    fi

    [ -n "$CC_VERSION" ] && LINE1+=" ${SEP} ${C_GRAY}v${CC_VERSION}${C_RESET}"

    echo -e "$LINE1"
fi

# ─── LINE 2: Context window detail ───────────────────────────────────────────
if [ "$SHOW_CONTEXT" = "true" ]; then
    USED_TOTAL=$((INPUT_TOKENS + OUTPUT_TOKENS + CACHE_CREATE + CACHE_READ))

    LINE2="$(progress_bar "$PCT" 15) ${CTX_COLOR}${C_BOLD}${PCT}%${C_RESET}"
    LINE2+=" ${C_GRAY}used${C_RESET}"

    LINE2+="  ${C_WHITE}in:${C_RESET}${C_CYAN}$(format_tokens_short "$TOTAL_INPUT")${C_RESET}"
    LINE2+=" ${C_WHITE}out:${C_RESET}${C_MAGENTA}$(format_tokens_short "$TOTAL_OUTPUT")${C_RESET}"

    if [ "$CACHE_READ" -gt 0 ] || [ "$CACHE_CREATE" -gt 0 ]; then
        LINE2+=" ${C_WHITE}cache:${C_RESET}${C_GREEN}$(format_tokens_short "$CACHE_READ")r${C_RESET}"
        [ "$CACHE_CREATE" -gt 0 ] && LINE2+="${C_ORANGE}+$(format_tokens_short "$CACHE_CREATE")w${C_RESET}"
    fi

    # Token remaining
    REMAINING_TOKENS=$((CTX_SIZE * REMAINING_PCT / 100))
    REMAIN_COLOR=$(color_for_pct "$PCT")
    LINE2+="  ${C_GRAY}(${C_RESET}${REMAIN_COLOR}$(format_tokens_short "$REMAINING_TOKENS") left${C_RESET}${C_GRAY} of $(format_tokens_short "$CTX_SIZE"))${C_RESET}"

    if [ "$EXCEEDS_200K" = "true" ]; then
        LINE2+=" ${C_RED}${C_BOLD}[>200k]${C_RESET}"
    fi

    echo -e "$LINE2"
fi

# ─── LINE 3: Code changes + API performance ──────────────────────────────────
if [ "$SHOW_STATS" = "true" ]; then
    LINE3=""

    if [ "$LINES_ADDED" -gt 0 ] || [ "$LINES_REMOVED" -gt 0 ]; then
        LINE3+="${C_GREEN}+${LINES_ADDED}${C_RESET} ${C_RED}-${LINES_REMOVED}${C_RESET} lines"
    fi

    if [ "$API_DURATION_MS" -gt 0 ] && [ "$DURATION_MS" -gt 0 ]; then
        API_DUR=$(format_duration "$API_DURATION_MS")
        API_PCT=$((API_DURATION_MS * 100 / DURATION_MS))
        [ -n "$LINE3" ] && LINE3+="  ${SEP}  "
        LINE3+="${C_WHITE}api:${C_RESET} ${C_CYAN}${API_DUR}${C_RESET} ${C_GRAY}(${API_PCT}% of session)${C_RESET}"
    fi

    if [ "$TOTAL_OUTPUT" -gt 0 ] && [ "$API_DURATION_MS" -gt 1000 ]; then
        API_SECS=$((API_DURATION_MS / 1000))
        TPS=$((TOTAL_OUTPUT / API_SECS))
        [ -n "$LINE3" ] && LINE3+="  ${SEP}  "
        LINE3+="${C_WHITE}speed:${C_RESET} ${C_PINK}${TPS} tok/s${C_RESET}"
    fi

    [ -n "$LINE3" ] && echo -e "$LINE3"
fi

# ─── LINE 4: Rate limits (if available) ──────────────────────────────────────
if [ "$SHOW_RATE_LIMITS" = "true" ] && { [ -n "$RL5_PCT" ] || [ -n "$RL7_PCT" ]; }; then
    LINE4=""
    if [ -n "$RL5_PCT" ]; then
        RL5_COLOR=$(color_for_pct "$RL5_PCT")
        RL5_RESET_FMT=$(format_reset "$RL5_RESET")
        LINE4+="${C_WHITE}5hr${C_RESET} $(progress_bar "$RL5_PCT" 10) ${RL5_COLOR}${RL5_PCT}%${C_RESET}"
        [ -n "$RL5_RESET_FMT" ] && LINE4+=" ${C_GRAY}⟳ ${RL5_RESET_FMT}${C_RESET}"
    fi
    if [ -n "$RL7_PCT" ]; then
        [ -n "$LINE4" ] && LINE4+="  ${SEP}  "
        RL7_COLOR=$(color_for_pct "$RL7_PCT")
        RL7_RESET_FMT=$(format_reset "$RL7_RESET")
        LINE4+="${C_WHITE}7day${C_RESET} $(progress_bar "$RL7_PCT" 10) ${RL7_COLOR}${RL7_PCT}%${C_RESET}"
        [ -n "$RL7_RESET_FMT" ] && LINE4+=" ${C_GRAY}⟳ ${RL7_RESET_FMT}${C_RESET}"
    fi
    echo -e "$LINE4"
fi

# ─── LINE 5: Environment info ─────────────────────────────────────────────────
if [ "$SHOW_ENV" = "true" ]; then
    ENV_PARTS=""
    [ "${CLAUDE_MD_COUNT:-0}" -gt 0 ] && ENV_PARTS+="${C_CYAN}${CLAUDE_MD_COUNT}${C_RESET}${C_GRAY} CLAUDE.md${C_RESET}"
    if [ "${MCP_COUNT:-0}" -gt 0 ]; then
        [ -n "$ENV_PARTS" ] && ENV_PARTS+="  ${SEP}  "
        ENV_PARTS+="${C_CYAN}${MCP_COUNT}${C_RESET}${C_GRAY} MCPs${C_RESET}"
    fi
    if [ "${HOOK_COUNT:-0}" -gt 0 ]; then
        [ -n "$ENV_PARTS" ] && ENV_PARTS+="  ${SEP}  "
        ENV_PARTS+="${C_CYAN}${HOOK_COUNT}${C_RESET}${C_GRAY} hooks${C_RESET}"
    fi
    [ -n "$ENV_PARTS" ] && echo -e "$ENV_PARTS"
fi

# ─── LINE 6: Tool activity (if any) ──────────────────────────────────────────
if [ "$SHOW_TOOLS" = "true" ] && [ -n "$TOOL_LINE" ]; then
    echo -e "${C_MAGENTA}⚡${C_RESET} ${C_DIM}${TOOL_LINE}${C_RESET}"
fi

# ─── LINE 7: Agent tracking (if any running) ─────────────────────────────────
if [ "$SHOW_AGENTS" = "true" ] && [ -n "$AGENT_LINE" ]; then
    echo -e "${C_BLUE}⚙${C_RESET} ${C_WHITE}agents:${C_RESET} ${C_DIM}${AGENT_LINE}${C_RESET}"
fi
