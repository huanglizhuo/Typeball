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
case "${1:-}" in
  --keys|--window) export_ivory; exit ;;
  ""|--wheels) ;;
  *) echo "Usage: bash Design/Typeball/export_app.sh [--window|--keys|--wheels]" >&2; exit 2 ;;
esac
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
extension SelectricCharacterMap {
    static func wheelRows(on page: KeyboardPage) -> [[String]] {
        guard page != .letters else { return bands }
        let keys = rows(on: page).flatMap { $0 }
        let mapping = Dictionary(uniqueKeysWithValues: zip(rows(on: .letters).flatMap { $0 }, keys))
        return bands.map { row in row.enumerated().map { index, letter in
            mapping[letter] ?? keys[index]
        } }
    }
}
let pages = Dictionary(uniqueKeysWithValues: KeyboardPage.allCases.map {
    ($0.rawValue, SelectricCharacterMap.wheelRows(on: $0))
})
FileHandle.standardOutput.write(try JSONEncoder().encode(pages))
SWIFT
xcrun swiftc ../../iOS/Shared/Core/{KeyboardLayout,SelectricLayout}.swift "$tmp/main.swift" -o "$tmp/layout"
"$tmp/layout" > "$tmp/keys.json"
PYTHONDONTWRITEBYTECODE=1 uv run --python 3.11 --with fonttools,numpy,shapely,triangle,pillow outlines.py "$tmp/mobile.json" "$tmp/keys.json"
"$blender" -b --factory-startup \
  --python-exit-code 1 -P build.py -- 0 mobile "$tmp/mobile.json"
if [[ "${1:-}" != --wheels ]]; then
  export_ivory
fi
