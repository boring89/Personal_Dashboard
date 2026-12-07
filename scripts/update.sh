#!/bin/sh
# Refresh data/usage.json from local Claude Code logs, commit it, and push.
# Safe to run unattended (used by the launchd schedule).
set -e
cd "$(dirname "$0")/.."
echo "--- $(date '+%Y-%m-%d %H:%M:%S') update"

has_remote=0
if git remote get-url origin >/dev/null 2>&1; then
  has_remote=1
  # Pick up code changes pushed from elsewhere before writing new data.
  git pull -q --rebase --autostash origin main || echo "warning: git pull failed, continuing"
fi

/usr/bin/python3 scripts/export_usage.py

git add data/usage.json
if git diff --cached --quiet -- data/usage.json; then
  echo "No usage changes to publish."
  exit 0
fi
# Commit only the data file, never anything else that happens to be staged.
git commit -q -m "Update usage data $(date '+%Y-%m-%d %H:%M')" -- data/usage.json

if [ "$has_remote" = 1 ]; then
  git push -q origin HEAD:main
  echo "Pushed. GitHub Pages refreshes in about a minute."
else
  echo "Committed locally (no 'origin' remote yet)."
fi
