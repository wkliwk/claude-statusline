# claude-statusline

A compact Claude Code statusline that shows your 5-hour and weekly usage, and tells you whether you are **behind or ahead of the pace** needed to use the whole weekly quota before it resets.

Built on ideas from [kamranahmedse/claude-statusline](https://github.com/kamranahmedse/claude-statusline) and [jarrodwatts/claude-hud](https://github.com/jarrodwatts/claude-hud).

## Preview

```
Opus 4.6 │ ✍️ 11% │ $2.50
my-project (main*) │ ▸ fixing login bug

current ●●●○◎○○○○○  30% ◎54% ⟳ 9:40pm (1h)
weekly  ●●●●●○○◎○○  50% ◎81% ⟳ dec 21, 3:00am (1d)
🟢 落後 -32% · 要 1.6%/h · 5h 目標 54%
```

## Lines

| # | Shows |
|---|-------|
| 1 | Model, context window used, session cost (and session time when available) |
| 2 | Directory, git branch (`*` = dirty), optional task label |
| 3 | `current` bar: 5-hour usage and when it resets |
| 4 | `weekly` bar: 7-day usage and when it resets |
| 5 | Pace line (see below) |

Usage bars turn green, orange, yellow and red as you use more of the quota.

## How to read the pace markers

Each usage bar has 10 cells.

| Symbol | Meaning |
|---|---|
| `●` | Used so far |
| `○` (cyan) | Still free, up to the end of the bar (100%) |
| `◎` (bold cyan) | Where pace says you should be, with the number after the percentage |

- **weekly**: `◎` is where you should be **right now** if you spread usage evenly from the start of the week to the reset. `50% ◎81%` means you have used 50% and an even pace would be at 81%.
- **current** (5-hour): `◎` is where you should be **by the end of this window** to finish the week at 100%.
- If `●` has passed `◎`, you are ahead of pace.

### The pace line

```
🟢 落後 -32% · 要 1.6%/h · 5h 目標 54%
```

| Part | Meaning |
|---|---|
| 🟢 落後 / 🟡 剛好 / 🔴 超前 | Behind pace (room to spend), on track, or ahead (slow down). "On track" means within 5 points of even pace |
| `-32%` | Weekly usage minus even-pace usage, in points |
| `要 1.6%/h` | Weekly quota you must use per hour to reach exactly 100% at the reset |
| `5h 目標 54%` | Where the 5-hour bar should be by the end of this window |
| `用唔盡` | Shown when the 5-hour limit makes it impossible to use the rest of the week |

### How it is computed

```
ideal       = time since week start / 7 days
gap         = used - ideal
per hour    = (100 - used) / hours until reset
5h target   = 5h used + per-hour need x hours left in this window
```

The 5-hour bar is converted to weekly units with one estimate: a full 5-hour window is about 12% of the weekly quota (`FIVE_TO_WEEK` in `pace.py`). Change it if your plan behaves differently. All figures are estimates.

## Requirements

- **macOS** or **Linux**
- `jq`, `git`, `bc`
- `python3` (optional; without it the pace markers and pace line are hidden and the bars stay plain)
- Claude Code v2.1.6+ (for rate limit data)

```bash
# macOS
brew install jq git

# Ubuntu/Debian
sudo apt install jq git bc
```

## Install

```bash
git clone https://github.com/wkliwk/claude-statusline.git
cd claude-statusline
bash install.sh
```

Then restart Claude Code. The installer copies `statusline.sh` and `pace.py` (as `statusline-pace.py`) into `~/.claude`, backs up an existing different statusline, and sets `statusLine` in `settings.json`.

## Task label (optional)

Line 2 can show a short label for what a session is doing. Write it to a file named after the working directory:

```bash
mkdir -p /tmp/claude && printf '%s\n' "fixing login bug" > "/tmp/claude/cc-task-$(printf '%s' "$PWD" | md5 -q).txt"
```

Remove the file to clear it. On Linux use `md5sum | cut -c1-8` in place of `md5 -q`.

## Update

```bash
cd claude-statusline
git pull
bash install.sh
```

## Uninstall

```bash
bash install.sh --uninstall
```

## Tests

```bash
python3 -m unittest
```

## How it works

Claude Code pipes JSON status data to `statusline.sh` on every update. The script reads it with `jq`, reads usage from the Anthropic usage endpoint (cached 60 s in `/tmp/claude`), and prints ANSI-coloured text.

For the pace markers it pipes that same usage JSON into `pace.py`, which does only arithmetic: no network, no files, no extra dependencies. It adds about 0.1 s. If `pace.py` is missing or fails, the markers and pace line disappear and everything else is unchanged.
