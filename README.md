# claude-statusline

A custom Claude Code statusline combining the clean UI of [kamranahmedse/claude-statusline](https://github.com/kamranahmedse/claude-statusline) with the detailed info from [jarrodwatts/claude-hud](https://github.com/jarrodwatts/claude-hud).

## What it shows

```
Opus 4.6 │ ●●●●●●○○○○ 63% (125k/200k) │ my-project (main*) │ 12m34s │ $0.45
5hr ●●●○○○○○○○ 28% ⟳ 7:00pm  │  7day ●●●●●●●●○○ 79% ⟳ Mar 10
⚡ Bash (npm test)
```

**Line 1:** Model, context window usage (bar + tokens), project + git branch/dirty, duration, cost
**Line 2:** 5-hour and 7-day rate limit bars with reset times (requires CC v2.1.6+)
**Line 3:** Current tool activity from transcript (if running)

## Requirements

- `jq`, `git`, `bc` (all available via Homebrew)
- Claude Code v2.1.6+ for rate limit data

## Install

```bash
bash install.sh
```

Then restart Claude Code.

## Uninstall

Restore your backup: `cp ~/.claude/statusline.sh.bak.* ~/.claude/statusline.sh`
