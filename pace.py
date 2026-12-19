#!/usr/bin/env python3
"""Pace helper for claude-statusline. No network, no files, no dependencies.

Reads the usage JSON that statusline.sh already has (Anthropic usage API shape)
on stdin and prints what the statusline needs. Prints nothing on any problem,
so the statusline falls back to plain bars.

  pace.py --sl    line 1: "<five_hour_marker_pct> <weekly_marker_pct>"
                  line 2: coloured pace line
  pace.py --line  only the coloured pace line
"""
import json
import sys
import time
from datetime import datetime

WEEK_SECS = 7 * 24 * 3600
# One full 5-hour window is worth about this share of the weekly quota.
# It is an estimate; change it if your plan behaves differently.
FIVE_TO_WEEK = 0.12
BAND = 5.0  # +/- percentage points counted as "on track"

LINE_STYLE = {
    "behind": ("\033[32m", "🟢 落後"),
    "on_track": ("\033[33m", "🟡 剛好"),
    "ahead": ("\033[31m", "🔴 超前"),
}


def iso_to_epoch(iso):
    if not iso:
        return None
    return datetime.fromisoformat(iso.replace("Z", "+00:00")).timestamp()


def compute(five, seven, now, five_to_week=FIVE_TO_WEEK):
    """Pacing maths. five / seven: {"used": percent, "resets_at": epoch seconds}."""
    used = float(seven["used"])
    reset = float(seven["resets_at"])
    start = reset - WEEK_SECS
    elapsed = min(max(now - start, 0.0), WEEK_SECS)
    hours_left = max(reset - now, 0.0) / 3600
    ideal = elapsed / WEEK_SECS * 100
    gap = used - ideal  # negative = behind pace = room to spend
    remaining = max(100.0 - used, 0.0)
    per_hour = remaining / hours_left if hours_left > 0 else 0.0
    max_burn = hours_left / 5 * five_to_week * 100  # most the 5h limit allows
    state = "behind" if gap < -BAND else "ahead" if gap > BAND else "on_track"

    out = {
        "state": state, "used": used, "ideal": ideal, "gap": gap,
        "remaining": remaining, "hours_left": hours_left, "per_hour": per_hour,
        "reachable": max_burn >= remaining, "max_burn": max_burn,
    }
    if five:
        f_used = float(five["used"])
        f_hours = max(float(five["resets_at"]) - now, 0.0) / 3600
        bar_per_hour = per_hour / (five_to_week * 100) * 100
        out["five_used"] = f_used
        out["five_target_end"] = min(f_used + bar_per_hour * f_hours, 100.0)
    return out


def status_line(r):
    color, label = LINE_STYLE[r["state"]]
    parts = [f"{label} {r['gap']:+.0f}%", f"要 {r['per_hour']:.1f}%/h"]
    if "five_target_end" in r:
        parts.append(f"5h 目標 {r['five_target_end']:.0f}%")
    if not r["reachable"]:
        parts.append("用唔盡")
    return f"{color}{' · '.join(parts)}\033[0m"


def _parse(raw):
    d = json.loads(raw)
    five, seven = d.get("five_hour") or {}, d.get("seven_day") or {}
    pick = lambda w: w.get("utilization_precise", w.get("utilization")) or 0.0
    five_u = {"used": pick(five), "resets_at": iso_to_epoch(five.get("resets_at"))}
    seven_u = {"used": pick(seven), "resets_at": iso_to_epoch(seven.get("resets_at"))}
    return (five_u if five_u["resets_at"] else None), seven_u


def pace_for(raw, now):
    """Return the compute() result, or None when there is nothing usable."""
    try:
        five, seven = _parse(raw)
        if not seven["resets_at"] or seven["resets_at"] <= now:
            return None
        return compute(five, seven, now)
    except Exception:
        return None


def sl_mode(raw, now):
    r = pace_for(raw, now)
    if not r:
        return ""
    ft = r.get("five_target_end")
    return f"{'' if ft is None else round(ft)} {round(r['ideal'])}\n{status_line(r)}"


def line_mode(raw, now):
    r = pace_for(raw, now)
    return status_line(r) if r else ""


def main(argv):
    now = time.time()
    fn = sl_mode if "--sl" in argv else line_mode if "--line" in argv else None
    if fn is None:
        print(__doc__)
        return 0
    out = fn(sys.stdin.read(), now)
    if out:
        print(out)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
