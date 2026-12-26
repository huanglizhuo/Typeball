#!/usr/bin/env bash
# Build iOS/Vendor/pinyin-data/: the Wanxiang dictionaries, trimmed and precompiled with
# librime on this Mac, so the phone never compiles anything.
#
#   build-pinyin-data.sh           build
#   build-pinyin-data.sh --check   run the quality and latency check (builds first if needed)
#   build-pinyin-data.sh --next    build only the next-word table (R44), leaving the rest alone
#   build-pinyin-data.sh --check-next    measure it on next-check.tsv (builds it first if needed)
#   build-pinyin-data.sh --check-touch   measure neighbour-key correction (R21) on synthetic mis-hits
#
#   WANXIANG_SRC=<checkout>   use a local rime_wanxiang checkout instead of downloading
#   MIN_WEIGHT=<n>            word frequency threshold, for tuning
#   NEXT_MIN_SCORE=<n>        next-word pruning, for tuning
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

# The 16 schemas and the default.yaml that lists them, from the one source schema.
schemas() { # destination
  python3 -I - "$src" "$1" <<'PY'
import sys
src, out = sys.argv[1:]
read = lambda name: open(f"{src}/{name}", encoding="utf-8").read()
base, default = read("clothtype_pinyin.schema.yaml"), read("default.yaml")


def swap(text, old, new):
    assert text.count(old) == 1, f"expected exactly one {old!r}"
    return text.replace(old, new)


# librime halves a spelling's weight per "fuzz" step. One step is not enough: a common fuzzy
# match then outranks the exact spelling (zong -> 中 above 总), so take five (1/32).
# The "_" marks count the steps; erase/xform drop the marks and keep only the last one.
STEPS = 5


def ranked_below(rule):
    _, pattern, replacement, _ = rule.split("/")
    return ([f"fuzz/{pattern}/{replacement}_/"] + ["fuzz/(_+)/${1}_/"] * (STEPS - 1)
            + [f"erase/^[^_]*_{{1,{STEPS - 1}}}[^_]*$/", "xform/_+//"])


# FuzzyPinyin letters, in the order the engines join them.
FUZZY = {
    "z": [r"fuzz/^([zcs])h/$1/", r"fuzz/^([zcs])([^h])/$1h${2}/"],  # z/zh c/ch s/sh
    "n": [r"fuzz/([aei])ng$/$1n/", r"fuzz/([aei])n$/$1ng/"],      # an/ang en/eng in/ing
    "l": [r"fuzz/^n/l/", r"fuzz/^l/n/"],                          # n/l
}
listed = []
for fuzzy in ("", "z", "n", "l", "zn", "zl", "nl", "znl"):
    prism = "clothtype_pinyin" + ("_" + fuzzy if fuzzy else "")
    rules = "".join(f"    - {line}\n" for letter in fuzzy for rule in FUZZY[letter] for line in ranked_below(rule))
    schema = swap(base, "    # FUZZY\n", rules)
    schema = swap(schema, "  dictionary: clothtype_pinyin\n",
                  f"  dictionary: clothtype_pinyin\n  prism: {prism}\n")
    private = swap(schema, "enable_user_dict: true", "enable_user_dict: false")
    for name, text in ((prism, schema), (prism + "_private", private)):
        text = swap(text, "schema_id: clothtype_pinyin\n", f"schema_id: {name}\n")
        open(f"{out}/{name}.schema.yaml", "w", encoding="utf-8").write(text)
        listed.append(f"  - schema: {name}\n")
default = swap(default, "  - schema: clothtype_pinyin\n", "".join(listed))
open(f"{out}/default.yaml", "w", encoding="utf-8").write(default)
PY
}

# Pinned sources into $work/wanxiang, the character set into $work/charset.txt.
sources() {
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
}

next_table() { # after sources
  mkdir -p "$out"
  python3 -I "$ios/Scripts/pinyin_dict.py" next "$work/wanxiang" "$work/charset.txt" "$out/next.sqlite"
}

build() {
  sources
  local d=$work/data
  schemas "$d"
  python3 -I "$ios/Scripts/pinyin_dict.py" build "$work/wanxiang" "$work/charset.txt" \
    "$min_weight" "$d/clothtype_pinyin.dict.yaml"
  deploy "$d"

  # Ship only what the contract lists; the dictionary source stays behind.
  rm -rf "$out"
  mkdir -p "$out/build"
  # The keyboard never runs maintenance, so it only ever reads build/.
  cp "$d/build/default.yaml" "$d/build/"clothtype_pinyin*.schema.yaml "$d/build/"clothtype_pinyin*.prism.bin \
    "$d/build/clothtype_pinyin.table.bin" "$out/build/"
  next_table
  echo "weight >= $min_weight:"
  (cd "$out" && find . -type f | sort | xargs stat -f '%10z  %N')
  du -sh "$out"
}

case ${1:-} in
  '') build ;;
  --check)
    [[ -d $out/build ]] || build
    mkdir "$work/check-user"
    status=0
    for schema in clothtype_pinyin clothtype_pinyin_znl; do
      echo "== check.tsv, $schema"
      "$work/bin/pinyin-tool" check "$out" "$work/check-user" "$src/check.tsv" "$schema" || status=1
    done
    echo "== variants.tsv"
    "$work/bin/pinyin-tool" cases "$out" "$work/check-user" "$src/variants.tsv" || status=1
    # librime writes build/ here only if it had to compile something.
    [[ ! -e $work/check-user/build ]] || { echo "librime compiled data at run time" >&2; status=1; }
    exit $status
    ;;
  --next)
    sources
    next_table
    ;;
  --check-next)
    [[ -f $out/next.sqlite ]] || { sources; next_table; }
    python3 -I "$ios/Scripts/pinyin_dict.py" next-check "$out/next.sqlite" "$src/next-check.tsv"
    ;;
  --check-touch)
    [[ -d $out/build ]] || build
    touch_part() { # part, probability that a correctly hit letter is flagged
      mkdir "$work/touch-$1-$2"
      "$work/bin/pinyin-tool" touch "$out" "$work/touch-$1-$2" "$src/check.tsv" \
        "$ios/Shared/Core/EnglishMix.swift" "$1" "$2"
    }
    # Independent parts in parallel, one rime user directory each.
    pids=()
    for p in 0.35 1.0; do
      for part in mishits correct prefixes; do
        touch_part "$part" "$p" >"$work/$part-$p.txt" & pids+=($!)
      done
    done
    for pid in "${pids[@]}"; do wait "$pid"; done
    for p in 0.35 1.0; do cat "$work/mishits-$p.txt" "$work/correct-$p.txt" "$work/prefixes-$p.txt"; done
    # Timed last, with nothing else of ours running.
    for p in 0.35 1.0; do touch_part latency "$p"; done
    ;;
  *) echo "usage: $0 [--check|--next|--check-next|--check-touch]" >&2; exit 2 ;;
esac
