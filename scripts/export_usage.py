#!/usr/bin/env python3
"""Export Claude Code token usage to data/usage.json (aggregates only).

Reads the local Claude Code transcripts (~/.claude/projects/**/*.jsonl),
de-duplicates API responses, and estimates what the same traffic would cost
at public Claude API list prices. Only daily / hourly / per-model totals are
written: no prompts, file paths or project names leave this machine.

Usage:  python3 scripts/export_usage.py [--out data/usage.json]
"""
import argparse
import glob
import json
import os
from datetime import datetime, timezone

# USD per million tokens: (input, output, cache_read).
# Cache writes: 1.25x input (5-minute TTL), 2x input (1-hour TTL).
# Source: Anthropic API pricing, checked 2026-12-07. Edit here when prices change.
PRICING = {
    "claude-fable-5-2":  (8.00, 40.00, 0.20),
    "claude-mythos-5-2": (8.00, 40.00, 0.20),
    "claude-fable-5-1":  (10.00, 50.00, 0.25),
    "claude-mythos-5-1": (10.00, 50.00, 0.25),
    "claude-fable-5":    (10.00, 50.00, 1.00),
    "claude-mythos-5":   (10.00, 50.00, 1.00),
    "claude-opus-5-5":   (4.00, 20.00, 0.20),
    "claude-opus-5":     (5.00, 25.00, 0.50),
    "claude-opus-4-8":   (5.00, 25.00, 0.50),
    "claude-opus-4-7":   (5.00, 25.00, 0.50),
    "claude-opus-4-6":   (5.00, 25.00, 0.50),
    "claude-opus-4-5":   (5.00, 25.00, 0.50),
    "claude-sonnet-5-5": (2.00, 10.00, 0.10),
    "claude-sonnet-5":   (2.00, 10.00, 0.20),
    "claude-sonnet-4-6": (3.00, 15.00, 0.30),
    "claude-sonnet-4-5": (3.00, 15.00, 0.30),
    "claude-haiku-5-5":  (0.10, 0.50, 0.01),
    "claude-haiku-4-5":  (1.00, 5.00, 0.10),
}
# Claude Haiku 5.5 bills prompts above 100K tokens at a higher rate.
HAIKU_55_LONG = (0.50, 2.50, 0.05)
FAST_MULTIPLIER = 2.0  # fast mode ("speed": "fast") is 2x standard

FIELDS = ("input", "output", "cache_write", "cache_read", "requests", "cost",
          "cost_input", "cost_output", "cost_cache_write", "cost_cache_read")


def price_for(model):
    if model in PRICING:
        return PRICING[model]
    # Tolerate dated / suffixed ids such as claude-opus-4-5-20251101.
    for key in sorted(PRICING, key=len, reverse=True):
        if model.startswith(key):
            return PRICING[key]
    return None


def cost_of(model, u):
    """Return (input, output, cache_write, cache_read) cost in USD."""
    p = price_for(model)
    if p is None:
        return (0.0, 0.0, 0.0, 0.0)
    inp = u.get("input_tokens") or 0
    out = u.get("output_tokens") or 0
    read = u.get("cache_read_input_tokens") or 0
    cc = u.get("cache_creation") or {}
    w5 = cc.get("ephemeral_5m_input_tokens")
    w1h = cc.get("ephemeral_1h_input_tokens")
    if w5 is None and w1h is None:
        w5, w1h = (u.get("cache_creation_input_tokens") or 0), 0
    w5, w1h = w5 or 0, w1h or 0
    if model.startswith("claude-haiku-5-5") and inp + read + w5 + w1h > 100_000:
        p = HAIKU_55_LONG
    pin, pout, pread = p
    k = (FAST_MULTIPLIER if u.get("speed") == "fast" else 1.0) / 1e6
    return (inp * pin * k, out * pout * k, (w5 * 1.25 + w1h * 2.0) * pin * k, read * pread * k)


def empty():
    return {k: 0 for k in FIELDS}


def add(bucket, model, u, parts):
    write = u.get("cache_creation_input_tokens") or 0
    for b in (bucket, bucket["by_model"].setdefault(model, empty())):
        b["input"] += u.get("input_tokens") or 0
        b["output"] += u.get("output_tokens") or 0
        b["cache_write"] += write
        b["cache_read"] += u.get("cache_read_input_tokens") or 0
        b["requests"] += 1
        b["cost"] += sum(parts)
        b["cost_input"] += parts[0]
        b["cost_output"] += parts[1]
        b["cost_cache_write"] += parts[2]
        b["cost_cache_read"] += parts[3]


def scan(roots):
    seen = set()
    days = {}
    hourly = {}
    unknown = set()
    for root in roots:
        for path in glob.glob(os.path.join(root, "**", "*.jsonl"), recursive=True):
            try:
                fh = open(path, encoding="utf-8", errors="replace")
            except OSError:
                continue
            with fh:
                for line in fh:
                    if '"usage"' not in line:
                        continue
                    try:
                        rec = json.loads(line)
                    except ValueError:
                        continue
                    msg = rec.get("message")
                    if not isinstance(msg, dict) or not msg.get("usage"):
                        continue
                    model = msg.get("model") or ""
                    if not model.startswith("claude-"):
                        continue  # skips "<synthetic>" placeholders
                    key = (msg.get("id"), rec.get("requestId"))
                    if key[0] and key in seen:
                        continue  # one response is logged once per content block
                    seen.add(key)
                    ts = rec.get("timestamp")
                    if not ts:
                        continue
                    local = datetime.fromisoformat(ts.replace("Z", "+00:00")).astimezone()
                    u = msg["usage"]
                    if price_for(model) is None:
                        unknown.add(model)
                    parts = cost_of(model, u)
                    day = local.strftime("%Y-%m-%d")
                    d = days.setdefault(day, dict(empty(), date=day, by_model={}))
                    add(d, model, u, parts)
                    h = hourly.setdefault(day, [0.0] * 24)
                    h[local.hour] += sum(parts)
    return days, hourly, unknown


def rounded(d):
    out = {k: (round(v, 4) if k.startswith("cost") else v) for k, v in d.items() if k != "by_model"}
    if "by_model" in d:
        out["by_model"] = {m: rounded(v) for m, v in sorted(d["by_model"].items())}
    return out


def main():
    ap = argparse.ArgumentParser()
    here = os.path.dirname(os.path.abspath(__file__))
    ap.add_argument("--out", default=os.path.join(here, "..", "data", "usage.json"))
    args = ap.parse_args()

    roots = [os.path.expanduser("~/.claude/projects"), os.path.expanduser("~/.config/claude/projects")]
    extra = os.environ.get("CLAUDE_CONFIG_DIR")
    if extra:
        roots.append(os.path.join(extra, "projects"))
    days, hourly, unknown = scan([r for r in roots if os.path.isdir(r)])

    # Claude Code prunes old transcripts, so keep days already exported
    # that are no longer on disk.
    old = {}
    if os.path.exists(args.out):
        with open(args.out, encoding="utf-8") as fh:
            try:
                old = json.load(fh)
            except ValueError:
                old = {}
    merged = {d["date"]: d for d in old.get("days", [])}
    merged.update({k: rounded(v) for k, v in days.items()})
    old_hourly = old.get("hourly", {})
    old_hourly.update({k: [round(x, 4) for x in v] for k, v in hourly.items()})

    now = datetime.now(timezone.utc).astimezone()
    payload = {
        "generated_at": now.isoformat(timespec="seconds"),
        "utc_offset": now.strftime("%z"),
        "currency": "USD",
        "note": "Estimated at Claude API list prices from local Claude Code logs.",
        "pricing": {m: {"input": p[0], "output": p[1], "cache_read": p[2]} for m, p in PRICING.items()},
        "unpriced_models": sorted(unknown),
        "days": [merged[k] for k in sorted(merged)],
        # keep the last 60 days of hourly detail
        "hourly": {k: old_hourly[k] for k in sorted(old_hourly)[-60:]},
    }
    strip = lambda d: {k: v for k, v in d.items() if k != "generated_at"}
    if old and strip(json.loads(json.dumps(payload))) == strip(old):
        print("No new usage since the last export; file left unchanged.")
        return
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, indent=1)
        fh.write("\n")
    today = now.strftime("%Y-%m-%d")
    t = merged.get(today, {})
    print(f"Wrote {os.path.normpath(args.out)}: {len(merged)} days; today ${t.get('cost', 0):.2f}")
    if unknown:
        print("Models without a price (counted as $0):", ", ".join(sorted(unknown)))


if __name__ == "__main__":
    main()
