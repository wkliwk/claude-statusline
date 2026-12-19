# claude-statusline: Product

## Overview

A statusline for Claude Code that keeps usage visible at a glance and answers one question: "Am I using my weekly quota at the right speed?" It is for Claude Code users on plans with a 5-hour and a weekly limit who want to use the whole weekly quota without hitting the 5-hour wall.

## Features

### Usage bars
- **Description:** 5-hour and weekly usage bars with percentage and time until reset.
- **User flow:** Install, restart Claude Code, read the bars under the header lines.
- **Acceptance criteria:**
  - Both bars show used percentage and a reset time.
  - Colour changes at 50%, 70% and 90% used.
  - If usage data cannot be read, the bars are hidden and the rest of the statusline still renders.

### Pace markers
- **Description:** A bold cyan `◎` on each bar and the matching percentage show where an even pace would be.
- **User flow:** Look at where `●` stands relative to `◎`. Behind it means room to spend; past it means slow down.
- **Acceptance criteria:**
  - Weekly marker equals elapsed share of the week; 5-hour marker equals the target for the end of the current window.
  - Cells between used and the end of the bar are cyan `○`.
  - With `pace.py` missing, bars and lines are identical to the version without pace.

### Pace line
- **Description:** One coloured line: state (behind, on track, ahead), gap in points, weekly percentage needed per hour, 5-hour target.
- **User flow:** Read the line; act on the colour.
- **Acceptance criteria:**
  - State changes at a gap of more than 5 points either way.
  - Needed per hour equals remaining quota divided by hours until reset.
  - The line is hidden when the weekly reset time has passed or the data is unusable.

### Installer
- **Description:** `install.sh` installs and uninstalls the script, helper and config.
- **Acceptance criteria:**
  - Install is repeatable and keeps an edited config.
  - An existing different statusline is backed up first.
  - Uninstall removes every file it installed and the `statusLine` setting.

## Out of Scope

- Alerts, notifications or Telegram messages.
- A web dashboard or menu bar widget.
- Per-task or per-model cost estimates.
- Changing which model runs or switching providers automatically.
