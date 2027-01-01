#!/bin/bash
# Take the raw App Store captures into raw/<locale>/, then compose screenshots/<locale>/.
# Builds from a scratch copy of iOS/ (IOS_DIR overrides) so the checkout stays untouched.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
IOS_DIR="${IOS_DIR:-$HERE/../../iOS}"
WORK="${WORK:-${TMPDIR:-/tmp}/typeball-store}"
SIM=Typeball-Store

mkdir -p "$WORK/iOS"
rsync -a --delete --exclude /build --exclude '*.xcodeproj' --exclude /UITests "$IOS_DIR/" "$WORK/iOS/"
mkdir -p "$WORK/iOS/UITests"
cp "$HERE/StoreShots.swift" "$WORK/iOS/UITests/"
(cd "$WORK/iOS" && bash Scripts/generate-project.sh >/dev/null)

UDID=$(xcrun simctl list devices | grep " $SIM (" | head -1 | grep -oE '[0-9A-F-]{36}' || true)
[ -n "$UDID" ] || UDID=$(xcrun simctl create $SIM com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max)
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl ui "$UDID" appearance light
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState discharging --batteryLevel 100 \
  --wifiBars 3 --cellularBars 4 --dataNetwork wifi --cellularMode active

XCB=(xcodebuild -project "$WORK/iOS/Typeball.xcodeproj" -scheme TypeballInputUITests -configuration Release
  -destination "id=$UDID" -derivedDataPath "$WORK/dd" -jobs 6)
# Release: no debug-only rows in Settings. Build once, then run per locale.
"${XCB[@]}" build-for-testing > "$WORK/build.log" 2>&1 || { grep "error:" "$WORK/build.log"; exit 1; }
for L in zh-Hans en-US; do
  mkdir -p "$HERE/raw/$L"
  xcrun simctl uninstall "$UDID" com.clothpath.typeball   # fresh draft and settings
  TEST_RUNNER_STORE_LOCALE=$L TEST_RUNNER_STORE_OUT="$HERE/raw/$L" "${XCB[@]}" test-without-building \
    > "$WORK/test-$L.log" 2>&1 || { grep "error:" "$WORK/test-$L.log"; exit 1; }
done
python3 "$HERE/compose.py"
