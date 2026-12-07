#!/bin/sh
# Build, install and launch the Watch app on a booted (or bootable) simulator.
#   scripts/run-watch.sh
#   OC_DEV_URL=http://127.0.0.1:4097 OC_DEV_TOKEN=… scripts/run-watch.sh
set -eu
cd "$(dirname "$0")/.."

NAME="${WATCH_NAME:-Apple Watch Series 12 (46mm)}"
WATCH_ID="${WATCH_ID:-$(xcrun simctl list devices available | grep -F "$NAME" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')}"
[ -n "$WATCH_ID" ] || { echo "No simulator named $NAME"; exit 1; }

xcodegen generate >/dev/null
xcodebuild -project OCWatch.xcodeproj -scheme OCWatch -sdk watchsimulator \
  -destination "platform=watchOS Simulator,name=${NAME}" -derivedDataPath build build >/dev/null

xcrun simctl boot "$WATCH_ID" 2>/dev/null || true
xcrun simctl install "$WATCH_ID" build/Build/Products/Debug-watchsimulator/OCWatch.app
xcrun simctl terminate "$WATCH_ID" com.jakedowns.ocwatch.watchkitapp 2>/dev/null || true

if [ -n "${OC_DEV_URL:-}" ] && [ -n "${OC_DEV_TOKEN:-}" ]; then
  SIMCTL_CHILD_OC_DEV_URL="$OC_DEV_URL" SIMCTL_CHILD_OC_DEV_TOKEN="$OC_DEV_TOKEN" \
    xcrun simctl launch "$WATCH_ID" com.jakedowns.ocwatch.watchkitapp
else
  xcrun simctl launch "$WATCH_ID" com.jakedowns.ocwatch.watchkitapp
fi
open -a Simulator
