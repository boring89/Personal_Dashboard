#!/bin/sh
# Install (or remove) a macOS launchd job that runs scripts/update.sh on a schedule.
#
#   ./scripts/install_schedule.sh            # every 60 minutes
#   ./scripts/install_schedule.sh 30         # every 30 minutes
#   ./scripts/install_schedule.sh --uninstall
#   ./scripts/install_schedule.sh --status
#
# Background jobs cannot read ~/Documents (macOS privacy protection), so the job
# works in its own clone of this repo under ~/Library/Application Support and
# pushes from there. Push once by hand first so your GitHub credentials are saved.
set -e

LABEL="local.claude-usage-dashboard"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DEST="$HOME/Library/Application Support/claude-usage-dashboard"
LOG="$HOME/Library/Logs/claude-usage-dashboard.log"
DOMAIN="gui/$(id -u)"

case "$1" in
  --uninstall)
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    echo "Schedule removed. The clone at \"$DEST\" was left in place; delete it if you like."
    exit 0 ;;
  --status)
    launchctl print "$DOMAIN/$LABEL" 2>/dev/null | grep -E "state|last exit|run interval" || echo "Not installed."
    echo "Log: $LOG"
    [ -f "$LOG" ] && tail -n 8 "$LOG"
    exit 0 ;;
esac

MINUTES="${1:-60}"
case "$MINUTES" in ''|*[!0-9]*) echo "Interval must be a number of minutes." >&2; exit 1 ;; esac
[ "$MINUTES" -ge 5 ] || { echo "Use an interval of at least 5 minutes." >&2; exit 1; }

SRC="$(cd "$(dirname "$0")/.." && pwd)"
REMOTE="$(git -C "$SRC" remote get-url origin 2>/dev/null)" || {
  echo "No 'origin' remote. Create the GitHub repo and push once first:" >&2
  echo "  git remote add origin <repo URL> && git push -u origin main" >&2
  exit 1
}

if [ -d "$DEST/.git" ]; then
  git -C "$DEST" remote set-url origin "$REMOTE"
  git -C "$DEST" pull -q --rebase --autostash origin main
else
  mkdir -p "$(dirname "$DEST")"
  git clone -q "$REMOTE" "$DEST"
fi
# Same commit identity as this repo.
for k in user.name user.email; do
  v="$(git -C "$SRC" config "$k" || true)"
  [ -n "$v" ] && git -C "$DEST" config "$k" "$v"
done

mkdir -p "$(dirname "$PLIST")" "$(dirname "$LOG")"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/sh</string>
    <string>$DEST/scripts/update.sh</string>
  </array>
  <key>StartInterval</key><integer>$((MINUTES * 60))</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key><string>/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin</string>
  </dict>
</dict>
</plist>
EOF

launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "Installed: runs every $MINUTES minutes (and once now)."
echo "Working clone: $DEST"
echo "Log: $LOG"
echo "Check with: ./scripts/install_schedule.sh --status"
