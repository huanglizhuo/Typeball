#!/usr/bin/env bash
# R30: measure the auto-correction limits with the app's own decision code (on this Mac).
set -euo pipefail
ios=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# AutoCapitalize needs UIKit, so build for Mac Catalyst.
xcrun swiftc -O -parse-as-library -target "$(uname -m)-apple-ios16.0-macabi" \
  -sdk "$(xcrun --show-sdk-path)" -Fsystem "$(xcrun --show-sdk-path)/System/iOSSupport/System/Library/Frameworks" \
  "$ios"/Shared/Core/{CandidateEngine,EnglishLanguageModel,EnglishMix,AutoCapitalize,KeyboardResources}.swift \
  "$ios/Scripts/measure-correction.swift" -o "$work/measure"
"$work/measure" "$ios/Shared/Resources" "$ios/Scripts/good-words.txt"
