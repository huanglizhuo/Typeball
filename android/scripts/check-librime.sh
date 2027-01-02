#!/bin/bash
# Runs iOS/Scripts/pinyin-tool.c "check" (top-1/top-5 hit rates, keystroke latency) and
# "features" (grammar, emoji option, no traditionalization, t9 comments, 4 shuangpin layouts,
# new fuzzy rules, rare chars, all 384 schemas) with the Android librime on a connected arm64 device.
# Usage: check-librime.sh [check.tsv] [schema]
# ANDROID_SERIAL picks the device.
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
vendor=$root/android/vendor/librime
data=$root/iOS/Vendor/pinyin-data
check_tsv=${1:-$root/iOS/Vendor/pinyin-data-src/check-extended.tsv}
schema=${2:-clothtype_pinyin}
lib=$vendor/lib/arm64-v8a
sdk=${ANDROID_HOME:-$HOME/Library/Android/sdk}
clang=("$sdk"/ndk/28.2.13676358/toolchains/llvm/prebuilt/*/bin/aarch64-linux-android26-clang)
adb=$sdk/platform-tools/adb
[[ -f $lib/librime.a ]] || { echo "run android/scripts/build-librime.sh first" >&2; exit 1; }
[[ -d $data ]] || { echo "run iOS/Scripts/build-pinyin-data.sh first" >&2; exit 1; }
[[ -f $check_tsv ]] || { echo "check file not found: $check_tsv" >&2; exit 1; }

out=$vendor/build/check
mkdir -p "$out"
# pinyin-tool.c was written for macOS; supply its one Apple-only call.
cat >"$out/compat.h" <<'H'
#include <time.h>
static inline unsigned long long clock_gettime_nsec_np(int clock) {
  struct timespec t;
  clock_gettime(clock, &t);
  return t.tv_sec * 1000000000ULL + t.tv_nsec;
}
H
"${clang[0]}" -O2 -Wall -D_GNU_SOURCE -include "$out/compat.h" -I "$vendor/include" \
  -c "$root/iOS/Scripts/pinyin-tool.c" -o "$out/pinyin-tool.o"
"${clang[0]}++" -static-libstdc++ "$out/pinyin-tool.o" -o "$out/pinyin-tool" \
  -Wl,--whole-archive "$lib/librime.a" -Wl,--no-whole-archive \
  "$lib"/lib{opencc,marisa,leveldb,yaml-cpp}.a -Wl,-z,max-page-size=16384

dir=/data/local/tmp/pinyin-check
"$adb" shell "rm -rf $dir && mkdir -p $dir/user"
"$adb" push -q "$out/pinyin-tool" "$check_tsv" "$dir/"
"$adb" push -q "$data" "$dir/data"
status=0
"$adb" shell "$dir/pinyin-tool check $dir/data $dir/user $dir/$(basename "$check_tsv") $schema" || status=$?
"$adb" shell "$dir/pinyin-tool features $dir/data $dir/user" || status=$?
"$adb" shell "rm -rf $dir"
exit $status
