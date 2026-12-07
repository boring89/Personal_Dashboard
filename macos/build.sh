#!/bin/sh
# Build Token Treasury (menu bar app + desktop widget) with Xcode.
#   ./build.sh            build only
#   ./build.sh install    build, copy to ~/Applications, and launch
set -e
cd "$(dirname "$0")"
xcodebuild -project TokenTreasury.xcodeproj -scheme TokenTreasury -configuration Release \
  -derivedDataPath build/dd build -quiet
APP=build/dd/Build/Products/Release/TokenTreasury.app
echo "Built $(pwd)/$APP"
if [ "$1" = "install" ]; then
  mkdir -p "$HOME/Applications"
  pkill -x TokenTreasury 2>/dev/null && sleep 1 || true
  rm -rf "$HOME/Applications/TokenTreasury.app"
  cp -R "$APP" "$HOME/Applications/"
  # Register the app so macOS finds its widget.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$HOME/Applications/TokenTreasury.app"
  open "$HOME/Applications/TokenTreasury.app"
  echo "Installed to ~/Applications and launched."
  echo "Menu bar: look for ◆. Desktop: right-click the desktop > Edit Widgets > search \"Token Treasury\"."
fi
