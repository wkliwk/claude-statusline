# claude-statusline

A custom Claude Code statusline combining the clean UI of [kamranahmedse/claude-statusline](https://github.com/kamranahmedse/claude-statusline) with the detailed info from [jarrodwatts/claude-hud](https://github.com/jarrodwatts/claude-hud).

## Preview

```
Opus 4.6 Bedrock │ my-project (main*↑2) │ 30m0s │ $2.50 │ v2.1.81
●●●●●●●●●●●○○○○ 75% used  in:15k out:35k cache:80kr+1kw  (50k left of 200k)
+500 -42 lines  │  api: 15m0s (50% of session)  │  speed: 38 tok/s
5hr ●●●○○○○○○○ 28% ⟳ 19:00  │  7day ●●●●●●●●○○ 79% ⟳ Mar 27
1 CLAUDE.md  │  3 MCPs  │  2 hooks
⚡ Bash (npm test)
⚙ agents: Research repo [Explore], Run tests [general-purpose]
```

## Lines

| # | Name | Shows |
|---|------|-------|
| 1 | **header** | Model + provider, project dir, git branch/dirty/ahead/behind, session duration, cost, CC version |
| 2 | **context** | Context window bar (15-wide), % used, token breakdown (in/out/cache read+write), tokens remaining, >200k warning |
| 3 | **stats** | Lines added/removed, API time (% of session), output speed (tok/s) |
| 4 | **rate_limits** | 5-hour and 7-day rate limit bars with color-coded thresholds and reset times |
| 5 | **env** | CLAUDE.md file count, MCP server count, hooks count |
| 6 | **tools** | Current tool being executed (with target file/command) |
| 7 | **agents** | Running subagents with description and type |

Lines 4-7 only appear when there is data to show.

## Requirements

- **macOS** or **Linux**
- `jq`, `git`, `bc`
- Claude Code v2.1.6+ (for rate limit data)

### Install dependencies

```bash
# macOS
brew install jq git

# Ubuntu/Debian
sudo apt install jq git bc
```

## Install

```bash
git clone https://github.com/YOUR_USERNAME/claude-statusline.git
cd claude-statusline
bash install.sh
```

Then restart Claude Code.

## Configuration

Toggle lines on/off by editing `~/.claude/statusline-config.json`:

```json
{
  "show_header": true,
  "show_context": true,
  "show_stats": true,
  "show_rate_limits": true,
  "show_env": true,
  "show_tools": true,
  "show_agents": true
}
```

Set any value to `false` to hide that line. Changes take effect immediately.

## Update

```bash
cd claude-statusline
git pull
bash install.sh
```

Your config file is preserved during updates.

## Uninstall

```bash
bash install.sh --uninstall
```

## How it works

Claude Code pipes JSON status data to the script via stdin on every update (~300ms). The script parses it with `jq`, gathers git info (cached 5s), reads the transcript for tool/agent activity (cached 2-3s), and outputs ANSI-colored text to stdout.

No external services, no Node.js, no background processes. Just a single bash script.
