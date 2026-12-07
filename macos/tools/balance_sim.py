#!/usr/bin/env python3
"""Simulate Token Tycoon's reservoir economy against real Claude usage.

Real requests (from ~/.claude/projects, or a cached stream.json) flow into
the token tank as three lanes: fresh output, context (input + cache writes)
and cache reads, each worth its real API price per *million* tokens in
in-game dollars (an Opus output token sells for ~$20). Buildings drain the
tank at a throughput in tokens/sec, most valuable lane first; the tank
overflows lowest-value-first. The real stream is replayed on a loop for as
many days as asked.

A greedy player checks in (every minute for the first 3 hours, then a few
times a day), buys whatever pays back fastest, refines lanes, spends Burn
credits on research and IPOs when it pays 25% more shares.

    python3 tools/balance_sim.py                 # first week, then 1 year
    python3 tools/balance_sim.py --days 730      # longer
Keep the constants in step with GameModel.swift.
"""
import argparse, glob, json, math, os, sys

SCALE = 1e6                      # in-game $ per real API $
LANES = ("output", "context", "cache")

# name, kind, base cost, effect per unit
BUILDINGS = [
    ("Prompt Monkey",   "thru", 500,         0.25),
    ("Junior Agent",    "thru", 8_000,       2.5),
    ("GPU Rack",        "thru", 250_000,     25),
    ("Cache Vault",     "cap",  200_000,     2_000_000),
    ("Data Center",     "thru", 10_000_000,  300),
    ("Fusion Plant",    "thru", 400_000_000, 4_000),
    ("Orbital Cluster", "syn",  1e9,         0.02),   # +2% of 7-day average inflow
    ("Dyson Cloud",     "val",  3e10,        0.10),   # +10% value
]
BASE_SYN = 0.05          # synthetic data everyone has: 5% of the 7-day average
GROWTH = 1.15
TIERS = [10, 25, 50, 100, 150, 200]
TIER_COST = [10, 50, 500, 5_000, 50_000, 500_000]
BASE_CAP = 2_000_000
REFINE_BASE = {"output": 20_000, "context": 200_000, "cache": 2_000_000}
REFINE_GROWTH = 10       # each refine level: lane value x1.5, cost x10
IPO = 5e9                # lifetime earnings for the first 10 shares
SHARE_BONUS = 0.03
SYN_CAP = 1.0


def load_stream():
    here = os.path.dirname(os.path.abspath(__file__))
    sys.path.insert(0, os.path.join(here, "..", "..", "scripts"))
    import export_usage as E
    from datetime import datetime
    seen, rows = set(), []
    for path in glob.glob(os.path.expanduser("~/.claude/projects/**/*.jsonl"), recursive=True):
        for line in open(path, encoding="utf-8", errors="replace"):
            if '"usage"' not in line:
                continue
            try:
                rec = json.loads(line)
            except ValueError:
                continue
            msg = rec.get("message")
            if not isinstance(msg, dict) or not msg.get("usage") or not (msg.get("model") or "").startswith("claude-"):
                continue
            key = (msg.get("id"), rec.get("requestId"))
            if key in seen or not rec.get("timestamp"):
                continue
            seen.add(key)
            u = msg["usage"]
            ci, co, cw, cr = E.cost_of(msg["model"], u)
            t = datetime.fromisoformat(rec["timestamp"].replace("Z", "+00:00")).timestamp()
            ctx = (u.get("input_tokens") or 0) + (u.get("cache_creation_input_tokens") or 0)
            rows.append((t, u.get("output_tokens") or 0, ctx, u.get("cache_read_input_tokens") or 0, co, ci + cw, cr))
    rows.sort()
    return rows


def fmt(v):
    for n, u in ((1e15, "Qa"), (1e12, "T"), (1e9, "B"), (1e6, "M"), (1e3, "K")):
        if abs(v) >= n:
            return f"{v / n:.2f}{u}"
    return f"{v:.1f}"


def simulate(stream, days, report_days, quiet=False, active_hours=3, checkins=4):
    t0 = stream[0][0]
    span = math.ceil((stream[-1][0] - t0) / 86400) * 86400
    n = len(BUILDINGS)
    owned = [0] * n; tiers = [0] * n; refine = {l: 0 for l in LANES}
    tank = {l: 0.0 for l in LANES}; tval = {l: 0.0 for l in LANES}   # tokens, value
    cash = run_earned = life = 0.0
    shares = ipos = 0
    credits = 400.0; cache_lv = 0; tank_lv = 0
    STEP = 60
    hist = []                    # (t, real $) for rush hour
    avg_tokens = {l: 0.0 for l in LANES}; avg_value = {l: 0.0 for l in LANES}   # per sec, 7-day EMA
    first = {}; ipo_t = None; active_until = active_hours * 3600
    si = 0; loop = 0
    out = []

    def lane_price(l):
        return (tval[l] / tank[l] if tank[l] > 0 else 0) * 1.5 ** refine[l]

    def eff(i):
        return BUILDINGS[i][3] * 2 ** tiers[i]

    def throughput():
        return sum(eff(i) * owned[i] for i in range(n) if BUILDINGS[i][1] == "thru") + 0.0

    def capacity():
        return (BASE_CAP + sum(eff(i) * owned[i] for i in range(n) if BUILDINGS[i][1] == "cap")) * 1.5 ** tank_lv

    def value_mult(rush):
        dy = 1 + sum(eff(i) * owned[i] for i in range(n) if BUILDINGS[i][1] == "val")
        return dy * (1 + SHARE_BONUS * shares) * (1 + 0.1 * cache_lv) * 1.25 * 1.25 * (2 if rush else 1)  # ach+streak

    def syn_frac():
        return min(SYN_CAP, BASE_SYN + sum(eff(i) * owned[i] for i in range(n) if BUILDINGS[i][1] == "syn"))

    t = 0.0
    income_ema = 0.0
    while t < days * 86400:
        # real inflow for this step
        real_cost = 0.0
        while True:
            row = stream[si]
            rt = row[0] - t0 + loop * span
            if rt >= t + STEP:
                break
            _, o, c, r, vo, vc, vr = row
            for l, k, v in (("output", o, vo), ("context", c, vc), ("cache", r, vr)):
                tank[l] += k; tval[l] += v * SCALE
                avg_tokens[l] += k / (7 * 86400); avg_value[l] += v * SCALE / (7 * 86400)
            real_cost += vo + vc + vr
            si += 1
            if si == len(stream):
                si = 0; loop += 1
        for l in LANES:   # EMA decay of the 7-day average
            avg_tokens[l] *= 1 - STEP / (7 * 86400); avg_value[l] *= 1 - STEP / (7 * 86400)
        # synthetic data
        f = syn_frac()
        for l in LANES:
            tank[l] += avg_tokens[l] * f * STEP; tval[l] += avg_value[l] * f * STEP
        hist.append((t, real_cost)); hist = [h for h in hist if h[0] > t - 600]
        rush = sum(h[1] for h in hist) >= 1.0
        credits += real_cost
        # overflow: drop lowest value first
        cap = capacity(); total = sum(tank.values())
        for l in sorted(LANES, key=lane_price):
            if total <= cap:
                break
            drop = min(tank[l], total - cap)
            if tank[l] > 0:
                tval[l] -= tval[l] * drop / tank[l]
            tank[l] -= drop; total -= drop
        # processing: the player clicks during the opening and 15 minutes per check-in
        active = t < active_until or (t % (86400 // checkins)) < 900
        budget = throughput() * STEP + (2 * STEP if active else 0)   # clicking early
        vm = value_mult(rush); earned = 0.0
        for l in sorted(LANES, key=lane_price, reverse=True):
            if budget <= 0 or tank[l] <= 0:
                continue
            take = min(budget, tank[l]); p = lane_price(l)
            earned += take * p * vm
            tval[l] -= tval[l] * take / tank[l]; tank[l] -= take; budget -= take
        cash += earned; run_earned += earned; life += earned
        income_ema += (earned / STEP - income_ema) * min(1, STEP / 3600)

        # player
        check = active or (t % (86400 // checkins)) < STEP
        if check:
            while credits >= 25 * 1.6 ** cache_lv + 0 and (tank_lv >= 5 or credits >= 20 * 2 ** tank_lv):
                if tank_lv < 5 and 20 * 2 ** tank_lv <= 25 * 1.6 ** cache_lv:
                    credits -= 20 * 2 ** tank_lv; tank_lv += 1
                else:
                    credits -= 25 * 1.6 ** cache_lv; cache_lv += 1
            for _ in range(2000):
                vm = value_mult(False)
                inc = max(income_ema, 1e-9)
                # marginal lane: lowest-value lane that still has stock after a minute
                backlog = [l for l in LANES if tank[l] > throughput() * 60]
                marg_price = min((lane_price(l) for l in backlog), default=0)
                opts = []
                for i in range(n):
                    if i > 0 and owned[i - 1] == 0 and owned[i] == 0:
                        continue
                    kind = BUILDINGS[i][1]
                    c = BUILDINGS[i][2] * GROWTH ** owned[i]
                    if kind == "thru":
                        g = eff(i) * marg_price * vm
                    elif kind == "cap":
                        g = inc * 0.02 if sum(tank.values()) >= capacity() * 0.95 else inc * 0.001
                    elif kind == "syn":
                        g = (eff(i) * sum(avg_value.values()) * vm) if syn_frac() < SYN_CAP else 0
                    else:
                        g = inc * eff(i) / (1 + sum(eff(j) * owned[j] for j in range(n) if BUILDINGS[j][1] == "val"))
                    if owned[i] == 0:
                        g = max(g, inc * 0.05)   # try everything once
                    opts.append((c / max(g, 1e-12), c, "b", i))
                    if tiers[i] < len(TIERS) and owned[i] >= TIERS[tiers[i]]:
                        c2 = BUILDINGS[i][2] * TIER_COST[tiers[i]]
                        opts.append((c2 / max(g * owned[i], 1e-12), c2, "u", i))
                for l in LANES:
                    c = REFINE_BASE[l] * REFINE_GROWTH ** refine[l]
                    share = 0.0
                    # share of income from this lane ~ processed value share; approximate with tank inflow value
                    tot = sum(avg_value.values()) or 1
                    share = avg_value[l] / tot
                    opts.append((c / max(inc * share * 0.5, 1e-12), c, "r", l))
                best = min(opts)
                if best[1] > cash:
                    break
                cash -= best[1]
                if best[2] == "b":
                    owned[best[3]] += 1
                    first.setdefault(best[3], t)
                elif best[2] == "u":
                    tiers[best[3]] += 1
                else:
                    refine[best[3]] += 1
            owed = int(10 * (life / IPO) ** (1 / 3)) if life > 0 else 0
            if run_earned >= IPO and owed - shares > 0 and owed - shares >= max(10, shares * 0.25):
                shares = owed; ipos += 1
                if ipo_t is None:
                    ipo_t = t
                owned = [0] * n; tiers = [0] * n; refine = {l: 0 for l in LANES}
                cash = 1_000.0 * shares   # IPO starter kit
                run_earned = 0.0
                active_until = t + 2 * 3600   # replays the opening after an IPO
        t += STEP
        d = t / 86400
        if t % 86400 == 0 and int(d) in report_days:
            out.append((int(d), shares, ipos, income_ema, cash, throughput(), capacity(), dict(refine), sum(owned), cache_lv))
        if t in (600, 3600, 3 * 3600, 6 * 3600, 12 * 3600) and not quiet:
            print(f"  t={t/3600:5.1f}h income {fmt(income_ema)}/s cash {fmt(cash)} thru {fmt(throughput())} tok/s owned {owned} tiers {tiers} refine {refine}")
    if not quiet:
        for i in range(n):
            ft = first.get(i)
            print(f"  {BUILDINGS[i][0]:16s} first at {('%.1fh' % (ft / 3600)) if ft is not None else '-':>8}")
        print(f"  first IPO: {('%.1f days' % (ipo_t / 86400)) if ipo_t else 'never'}")
        print(f"  {'day':>4} {'shares':>6} {'IPOs':>4} {'income/s':>9} {'cash':>9} {'tok/s':>8} {'tank':>8} refine")
        for d, sh, ip, inc, c, th, cap, rf, ow, cl in out:
            print(f"  {d:4d} {sh:6d} {ip:4d} {fmt(inc):>9} {fmt(c):>9} {fmt(th):>8} {fmt(cap):>8} {rf} bld={ow} cacheLv={cl}")
    return out


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--days", type=int, default=365)
    ap.add_argument("--stream", help="cached stream.json (list of rows) instead of reading the logs")
    a = ap.parse_args()
    stream = json.load(open(a.stream)) if a.stream else load_stream()
    real = sum(r[4] + r[5] + r[6] for r in stream)
    print(f"Replaying {len(stream)} real requests (${real:.0f}) on a loop")
    simulate(stream, a.days, {1, 2, 3, 7, 14, 30, 90, 180, 365, 730})
