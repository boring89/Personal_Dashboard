# Claude Usage Dashboard

A static dashboard (plain HTML/CSS/JS, no build step) that shows how much Claude Code
usage would cost at Claude API list prices: today, last 7 days, this month, daily
history by model, today by hour, and where the cost goes (cache read / write, output, input).

## How it works

```
~/.claude/projects/**/*.jsonl  ──►  scripts/export_usage.py  ──►  data/usage.json  ──►  index.html (GitHub Pages)
```

- `scripts/export_usage.py` reads local Claude Code transcripts, de-duplicates responses,
  and writes **aggregates only** (per day, per hour, per model). No prompts, file paths or
  project names are exported.
- Days already exported are kept even after Claude Code prunes old transcripts.
- Prices live in the `PRICING` table at the top of the script. Edit it when prices change.

## Update the data

```bash
./scripts/update.sh
```

Runs the export, commits `data/usage.json` and pushes it.

## Update automatically (macOS)

After the first manual `git push` (so your GitHub credentials are saved):

```bash
./scripts/install_schedule.sh        # every 60 minutes; pass e.g. 30 for every 30
./scripts/install_schedule.sh --status
./scripts/install_schedule.sh --uninstall
```

This installs a launchd job. macOS blocks background jobs from reading `~/Documents`,
so the job keeps its own clone in `~/Library/Application Support/claude-usage-dashboard`
and pushes from there. Runs only while the Mac is on and you are logged in; a commit is
made only when the numbers changed. Log: `~/Library/Logs/claude-usage-dashboard.log`.

Once the schedule is on, run `git pull` in this folder before editing, and don't run
`update.sh` here as well, so the two copies don't both commit data.

## Preview locally

```bash
python3 -m http.server 8000
```

Then open http://localhost:8000.

## Token Tycoon (macOS app)

`macos/` holds a menu bar app (`macos/build.sh install`) with a desktop
widget and an idle game driven by real usage:

- Every Claude request pours its tokens into a **token tank** in three
  lanes: fresh output, context (input + cache writes) and cache reads.
  Each token sells for its API price per million tokens (an Opus output
  token: $20).
- Buildings add **throughput** (tokens sold per second, most valuable lane
  first), **tank space** (overflow spills the cheapest tokens),
  **synthetic data** (a share of your 7-day average, for quiet days) or
  **value**. Lanes can be refined for higher prices.
- Real usage also drives **Rush Hour** (x2 while you spend $1+ in 10
  minutes), a **streak** bonus, **daily contracts**, and **Burn credits**
  ($1 of usage = 1 credit) for perks and permanent research.
- IPOs reset the empire for shares owed on the cube root of lifetime
  earnings, which keeps months of play from running away.
  `python3 macos/tools/balance_sim.py` replays your real usage for a year
  to check the pacing.

## Caveats

- This is an **estimate** of API-equivalent cost. Subscription plans (Pro / Max) are billed
  differently.
- Only Claude Code sessions on this machine are counted; claude.ai chats are not in the logs.
- On a free GitHub plan, GitHub Pages sites are public: anyone with the URL can see your
  daily spend totals.
