#!/bin/bash
# Run from macOS. No Blender or Python dependency at app build time.
set -eu
cd "$(dirname "$0")"
blender="${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}"
export_keys() {
  "$blender" -b Phone/Keyboard.blend --python-exit-code 1 -P Phone/key_travel.py
}
export_window() {
  "$blender" -b Phone/Keyboard.blend --python-exit-code 1 -P studio.py
}
case "${1:-}" in
  --keys) export_keys; exit ;;
  --window) export_window; exit ;;
  ""|--wheels) ;;
  *) echo "Usage: bash Typeball/export_app.sh [--window|--keys|--wheels]" >&2; exit 2 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
let pages = Dictionary(uniqueKeysWithValues: KeyboardPage.allCases.map {
    ($0.rawValue, SelectricCharacterMap.wheelRows(on: $0))
})
FileHandle.standardOutput.write(try JSONEncoder().encode(pages))
SWIFT
xcrun swiftc ../Shared/Core/{KeyboardLayout,SelectricLayout}.swift "$tmp/main.swift" -o "$tmp/layout"
"$tmp/layout" > "$tmp/keys.json"
PYTHONDONTWRITEBYTECODE=1 uv run --python 3.11 --with fonttools,numpy,shapely,triangle,pillow outlines.py "$tmp/mobile.json" "$tmp/keys.json"
"$blender" -b --factory-startup \
  --python-exit-code 1 -P build.py -- 0 mobile "$tmp/mobile.json"
if [[ "${1:-}" != --wheels ]]; then
  export_window
  export_keys
fi
