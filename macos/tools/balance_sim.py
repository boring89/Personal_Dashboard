#!/usr/bin/env python3
"""Simulate Token Tycoon's economy to check pacing.

A greedy player buys whatever pays back fastest (building or x2 upgrade),
clicks a little, and optionally spends Burn credits on perks. Prints when
each building is first bought and when the first IPO becomes possible.
`--long` instead plays months of real-time: the app earns 24/7 from the
menu bar, the player checks in a few times a day, buys greedily, catches
golden tokens and IPOs whenever it pays at least 25% more shares. It checks
that nothing runs away (shares, income, cash) over a year or two.
Keep the constants in step with GameModel.swift / Achievements.swift.
"""
import argparse, math

B = [  # name, base cost, base rate
    ("Prompt Monkey", 15, 0.1), ("Junior Agent", 180, 1), ("GPU Rack", 2_500, 8),
    ("Cache Vault", 35_000, 47), ("Data Center", 500_000, 260), ("Fusion Plant", 7_500_000, 1_400),
    ("Orbital Cluster", 120_000_000, 7_800), ("Dyson Cloud", 2_000_000_000, 44_000),
]
PERK_COST = lambda k, n: {"overclock": 10, "angel": 15 * 1.3 ** n, "cache": 25 * 1.6 ** n}[k]
GROWTH = 1.15
TIERS = [10, 25, 50, 100, 150, 200]
TIER_COST = [10, 50, 500, 5_000, 50_000, 500_000]
IPO = 1e11

def fmt_t(s):
    h, m = divmod(int(s) // 60, 60)
    return f"{h}h{m:02d}m"

def run(hype, clicks_per_sec, burn_per_day, start_burn, perks, hours, quiet=False, cfg=None):
    cfg = cfg or {}
    b = cfg.get("buildings", B); growth = cfg.get("growth", GROWTH)
    tier_cost = cfg.get("tier_cost", TIER_COST); ipo = cfg.get("ipo", IPO)
    perk_cost = cfg.get("perk_cost")
    n = len(b)
    owned = [0] * n; tiers = [0] * n
    cash = earned = 0.0; t = 0.0; dt = 1.0
    burn = start_burn; overclock_until = -1; cache_lv = 0; angel_uses = 0
    first = {}; ipo_t = None
    while t < hours * 3600:
        mult = hype * (1 + 0.1 * cache_lv) * (1 + 0.005 * len(first)) * (2 if t < overclock_until else 1)
        rates = [b[i][2] * 2 ** tiers[i] for i in range(n)]
        inc = sum(rates[i] * owned[i] for i in range(n)) * mult
        click = clicks_per_sec * (1 + inc * 0.0)  # clicks matter early only
        cash += (inc + click) * dt; earned += (inc + click) * dt
        burn += burn_per_day / 86400 * dt
        if perks and perk_cost:
            oc = perk_cost("overclock", 0)
            if t >= overclock_until and burn >= oc and inc > 0:
                burn -= oc; overclock_until = t + 600
            gc = perk_cost("cache", cache_lv)
            if burn >= gc + oc:
                burn -= gc; cache_lv += 1
            ac = perk_cost("angel", angel_uses)
            if burn >= ac + gc and inc > 0:
                burn -= ac; angel_uses += 1; g = inc * 1800; cash += g; earned += g
        # greedy buying
        while True:
            best = None
            for i in range(n):
                if i > 0 and owned[i - 1] == 0 and owned[i] == 0: continue
                c = b[i][1] * growth ** owned[i]
                gain = rates[i] * mult
                best = min(best or (1e300,), (c / gain, c, "b", i))
                if tiers[i] < len(TIERS) and owned[i] >= TIERS[tiers[i]]:
                    c = b[i][1] * tier_cost[tiers[i]]
                    gain = rates[i] * owned[i] * mult
                    best = min(best, (c / gain, c, "u", i))
            if best is None or best[1] > cash: break
            _, c, kind, i = best
            cash -= c
            if kind == "b":
                owned[i] += 1
                if i not in first: first[i] = t
            else:
                tiers[i] += 1
        if ipo_t is None and earned >= ipo: ipo_t = t
        t += dt if t < 3600 else 10
        dt = 1 if t < 3600 else 10
    if not quiet:
        for i in range(n):
            print(f"  {b[i][0]:16s} first bought at {fmt_t(first[i]) if i in first else '-':>8}   owned {owned[i]}")
        print(f"  IPO possible at {fmt_t(ipo_t) if ipo_t else 'not within ' + str(hours) + 'h'}; earned {earned:.3g}")
    return first, ipo_t

def shares_owed(lifetime):
    return int(10 * (lifetime / IPO) ** (1 / 3)) if lifetime > 0 else 0

def long_run(days, checkins=4, hype=1.8, burn_per_day=80, ach=0.30):
    n = len(B); shares = ipos = cache = 0; burn = 400.0
    owned = [0] * n; tiers = [0] * n; cash = run_earned = life = 0.0
    step = 600; t = 0
    print(f"  {'day':>5} {'shares':>7} {'IPOs':>5} {'income/s':>10} {'cash':>10} {'cache':>5} {'buildings':>9}")
    while t < days * 86400:
        mult = hype * (1 + 0.02 * shares) * (1 + 0.1 * cache) * (1 + ach)
        rates = [B[i][2] * 2 ** tiers[i] for i in range(n)]
        inc = sum(rates[i] * owned[i] for i in range(n)) * mult + 1
        cash += inc * step; run_earned += inc * step; life += inc * step
        burn += burn_per_day * step / 86400
        if t % (86400 // checkins) == 0:
            for _ in range(7):   # golden tokens during a ~15 minute visit
                g = max(min(cash * 0.15, inc * 900), inc * 90)
                cash += g; run_earned += g; life += g
            while burn >= 25 * 1.6 ** cache:
                burn -= 25 * 1.6 ** cache; cache += 1
            while True:
                best = None
                for i in range(n):
                    if i > 0 and owned[i - 1] == 0 and owned[i] == 0: continue
                    c = B[i][1] * GROWTH ** owned[i]
                    best = min(best or (1e308,), (c / (rates[i] * mult), c, "b", i))
                    if tiers[i] < len(TIERS) and owned[i] >= TIERS[tiers[i]]:
                        c = B[i][1] * TIER_COST[tiers[i]]
                        best = min(best, (c / (rates[i] * owned[i] * mult), c, "u", i))
                if best[1] > cash: break
                cash -= best[1]
                if best[2] == "b": owned[best[3]] += 1
                else: tiers[best[3]] += 1
            gain = shares_owed(life) - shares
            if run_earned >= IPO and gain > 0 and gain >= max(10, shares * 0.25):
                shares += gain; ipos += 1
                owned = [0] * n; tiers = [0] * n; cash = run_earned = 0.0
        t += step
        d = t // 86400
        if t % 86400 == 0 and d in (1, 7, 30, 90, 180, 365, 730):
            print(f"  {d:5d} {shares:7d} {ipos:5d} {inc:10.3g} {cash:10.3g} {cache:5d} {sum(owned):9d}")

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--hype", type=float, default=1.8)
    ap.add_argument("--hours", type=float, default=200)
    ap.add_argument("--long", action="store_true", help="simulate two years instead")
    a = ap.parse_args()
    if a.long:
        print("Two years, 4 visits a day, $80/day real usage:"); long_run(730, hype=a.hype)
        print("Heavy user, 12 visits a day, $300/day (Hype x4):"); long_run(730, 12, 4, 300)
        raise SystemExit
    print("No perks:"); run(a.hype, 1, 0, 0, False, a.hours)
    print("Perks, 400 starting Burn + 80/day:")
    run(a.hype, 1, 80, 400, True, a.hours, cfg={"perk_cost": PERK_COST})
