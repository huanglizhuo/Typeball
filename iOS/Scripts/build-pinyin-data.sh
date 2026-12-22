#!/usr/bin/env bash
# Build iOS/Vendor/pinyin-data/: the Wanxiang dictionaries, trimmed and precompiled with
# librime on this Mac, so the phone never compiles anything.
#
#   build-pinyin-data.sh           build
#   build-pinyin-data.sh --check   run the quality and latency check (builds first if needed)
#
#   WANXIANG_SRC=<checkout>   use a local rime_wanxiang checkout instead of downloading
#   MIN_WEIGHT=<n>            word frequency threshold, for tuning
set -euo pipefail

ios=$(cd "$(dirname "$0")/.." && pwd)
src=$ios/Vendor/pinyin-data-src
out=$ios/Vendor/pinyin-data
min_weight=${MIN_WEIGHT:-200}

wanxiang_commit=aa1a3350729ed4d6fa6295c01f8c3c14042cbadd
librime_version=1.19.0
librime_sha256=cf6ab85ebf5b4ac63db1ca227520e4d7c3a149601691f42d8cfa2872da956154

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fetch() { # url sha256 destination
  curl -fsSL --retry 3 -o "$3" "$1"
  verify "$2" "$3"
}
verify() { # sha256 file
  echo "$1  $2" | shasum -a 256 -c - >/dev/null || { echo "checksum mismatch: $2" >&2; exit 1; }
}

# librime's official macOS release, a developer-machine build tool only.
mkdir "$work/download" "$work/librime" "$work/bin"
fetch "https://github.com/rime/librime/releases/download/$librime_version/rime-$librime_version-macOS-universal.tar.bz2" \
  "$librime_sha256" "$work/download/librime.tar.bz2"
tar -xjf "$work/download/librime.tar.bz2" -C "$work/librime"
rime=$work/librime/dist
clang -O2 -Wall -I "$rime/include" "$ios/Scripts/pinyin-tool.c" \
  "$rime/lib/librime.1.dylib" -Wl,-rpath,"$rime/lib" -o "$work/bin/pinyin-tool"

deploy() { # data dir holding yaml + dictionaries -> <dir>/build
  DYLD_LIBRARY_PATH="$rime/lib" "$rime/bin/rime_deployer" --build "$1" "$1" "$1/build" >"$work/deploy.log" 2>&1 \
    && ! grep -q '^E' "$work/deploy.log" || { cat "$work/deploy.log" >&2; exit 1; }
}

build() {
  mkdir "$work/wanxiang" "$work/charset" "$work/data" "$work/user"
  local path sha
  while read -r path sha; do
    if [[ -n ${WANXIANG_SRC:-} ]]; then
      cp "$WANXIANG_SRC/$path" "$work/wanxiang/"
      verify "$sha" "$work/wanxiang/${path##*/}"
    else
      fetch "https://raw.githubusercontent.com/amzxyz/rime_wanxiang/$wanxiang_commit/$path" \
        "$sha" "$work/wanxiang/${path##*/}"
    fi
  done <<'SOURCES'
dicts/jichu.dict.yaml 44b1c395196dd25c8ae04b6d42ddd5fa96df839c903d5fb1d32d35696d77b25e
dicts/zi.dict.yaml 72d19be950e11a71688b1991534f35ddc9a56fcbf6692baa7524cdf8be478777
dicts/duoyin.dict.yaml ce9592586d3a3beac7853c9f38f6579af00c8d83898e33117ce4bb1e0d1bb3b1
dicts/diming.dict.yaml cebdd0e396dcf8d76ef28a9f87be1df47c27e315e11b017af7ee814055a3b1dd
dicts/mingren.dict.yaml a0b986fe792a0b4224aa07a941d801d18cc1ec25daa63782848ae5b21c8dacbb
lua/data/charset.reverse.bin dbf8049c1f2f616a0a2ebd7b439cc94ea188805fd2c4b8dba2c4cabdf55de9e8
SOURCES

  # Character set: 通用规范汉字表 (8105), read from Wanxiang's own character-set database
  # by letting a throwaway schema show each character's tags as its candidate comment.
  local c=$work/charset
  cp "$src/default.yaml" "$c/"
  cat >"$c/clothtype_pinyin.schema.yaml" <<'YAML'
schema: {schema_id: clothtype_pinyin, name: charset, version: "1"}
engine:
  processors: [speller]
  segmentors: [abc_segmentor]
  translators: [script_translator]
  filters: [reverse_lookup_filter@tags]
speller: {alphabet: zyxwvutsrqponmlkjihgfedcba}
translator: {dictionary: zi, enable_sentence: false, enable_completion: false, enable_user_dict: false}
tags: {tags: [abc], dictionary: charset, overwrite_comment: true}
YAML
  python3 -I - "$work/wanxiang/zi.dict.yaml" "$c/zi.dict.yaml" <<'PY'
import sys, unicodedata
with open(sys.argv[1], encoding="utf-8") as f, open(sys.argv[2], "w", encoding="utf-8") as out:
    body = False
    out.write('---\nname: zi\nversion: "1"\nsort: by_weight\n...\n')
    for line in f:
        if body and "\t" in line:
            word, pinyin = line.split("\t")[:2]
            code = unicodedata.normalize("NFD", pinyin.strip()).replace("u\u0308", "v")
            out.write(word + "\t" + "".join(x for x in code if not unicodedata.combining(x)) + "\n")
        body = body or line.rstrip() == "..."
PY
  deploy "$c"
  cp "$work/wanxiang/charset.reverse.bin" "$c/build/"
  python3 -I "$ios/Scripts/pinyin_dict.py" syllables "$work/wanxiang" \
    | "$work/bin/pinyin-tool" charset "$c" "$work/user" | LC_ALL=C sort -u >"$work/charset.txt"
  local count
  count=$(wc -l <"$work/charset.txt")
  ((count >= 8105 && count < 8300)) || { echo "unexpected charset size $count" >&2; exit 1; }

  local d=$work/data
  cp "$src/default.yaml" "$src/clothtype_pinyin.schema.yaml" "$d/"
  python3 -I "$ios/Scripts/pinyin_dict.py" build "$work/wanxiang" "$work/charset.txt" \
    "$min_weight" "$d/clothtype_pinyin.dict.yaml"
  deploy "$d"

  # Ship only what the contract lists; the dictionary source stays behind.
  rm -rf "$out"
  mkdir -p "$out/build"
  cp "$d/default.yaml" "$d/clothtype_pinyin.schema.yaml" "$out/"
  cp "$d/build/default.yaml" "$d/build/clothtype_pinyin.schema.yaml" \
    "$d/build/clothtype_pinyin".{table,prism,reverse}.bin "$out/build/"
  echo "weight >= $min_weight:"
  (cd "$out" && find . -type f | sort | xargs stat -f '%10z  %N')
  du -sh "$out"
}

case ${1:-} in
  '') build ;;
  --check)
    [[ -d $out ]] || build
    mkdir "$work/check-user"
    "$work/bin/pinyin-tool" check "$out" "$work/check-user" "$src/check.tsv"
    ;;
  *) echo "usage: $0 [--check]" >&2; exit 2 ;;
esac
