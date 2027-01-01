#!/bin/bash
# Run from macOS. No Blender or Python dependency at app build time.
set -eu
cd "$(dirname "$0")"
blender="${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export_ivory() {
  local cradle=Phone/Ivory/Cradle
  "$blender" -b "$cradle/Ivory.blend" --python-exit-code 1 -P "$cradle/wide.py"
  "$blender" -b "$cradle/Ivory-System.blend" --python-exit-code 1 -P "$cradle/export_ios.py" -- "$tmp/wide"
  uv run --with pillow "$cradle/export_ios.py" "$tmp/wide" ../../iOS/MechanicalUI/selectric
  "$blender" -b "$cradle/Ivory.blend" --python-exit-code 1 -P "$cradle/export_ios.py" -- "$tmp/layers"
  uv run --with pillow "$cradle/export_ios.py" "$tmp/layers" ../../iOS/MechanicalUI/selectric
}
wheels() {
  PYTHONDONTWRITEBYTECODE=1 uv run --python 3.11 --with fonttools,numpy,shapely,triangle,pillow outlines.py "$tmp/mobile.json" "$tmp/keys.json"
  "$blender" -b --factory-startup \
    --python-exit-code 1 -P build.py -- 0 mobile "$tmp/mobile.json"
}
# R67.7: the nine-key wheel is Android only. Its page is read from the Kotlin TypeWheel and
# written to the app's assets alone; the shell and grain come from iOS at build time.
nine_key() {
  local wheel=../../android/core/src/main/kotlin/com/clothpath/typeball/core/TypeWheel.kt
  export TYPEBALL_OUT="$PWD/../../android/app/src/main/assets/selectric"
  mkdir -p "$TYPEBALL_OUT"
  uv run --python 3.11 python - "$wheel" <<'PY' > "$tmp/keys.json"
import json, re, sys
name, rows = re.search(r'NINE_KEY\("([^"]+)", listOf\((.*?)\), "', open(sys.argv[1], encoding="utf-8").read()).groups()
print(json.dumps({name: [list(row) for row in re.findall(r'"([^"]*)"', rows)]}))
PY
  wheels
}
case "${1:-}" in
  --keys|--window) export_ivory; exit ;;
  --nine-key) nine_key; exit ;;
  ""|--wheels) ;;
  *) echo "Usage: bash Design/Typeball/export_app.sh [--window|--keys|--wheels|--nine-key]" >&2; exit 2 ;;
esac
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
let pages = Dictionary(uniqueKeysWithValues: TypeWheel.allCases.map { ($0.rawValue, $0.bands) })
FileHandle.standardOutput.write(try JSONEncoder().encode(pages))
SWIFT
xcrun swiftc ../../iOS/Shared/Core/TypeWheel.swift "$tmp/main.swift" -o "$tmp/layout"
"$tmp/layout" > "$tmp/keys.json"
wheels
if [[ "${1:-}" != --wheels ]]; then
  export_ivory
fi
