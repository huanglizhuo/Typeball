#!/usr/bin/env bash
# Build iOS/Vendor/pinyin-data/: shared Wanxiang dictionaries (iOS + Android),
# pruned .gram language model (librime-octagram), OpenCC Emoji .ocd2 dictionary
# (no Traditional Chinese), 384 schemas (full + T9 + 4 double-pinyin x 32 fuzzy x
# normal/private), and next.sqlite.
#
#   build-pinyin-data.sh                full build
#   build-pinyin-data.sh --check        full A/B evaluation + feature checks (builds first if missing)
#   build-pinyin-data.sh --next         rebuild only next.sqlite
#   build-pinyin-data.sh --check-next   measure next.sqlite on next-check.tsv
#   build-pinyin-data.sh --check-touch  measure neighbour-key correction (R21) on synthetic mis-hits
#   build-pinyin-data.sh --gram-only    rebuild only wanxiang.gram
#
# Environment overrides:
#   CACHE_DIR=<dir>            download cache (default ~/.cache/clothtype-pinyin)
#   WANXIANG_SRC=<dir>         local dir holding RIME-LMDG dicts/ and rime_wanxiang opencc/
#   WANXIANG_GRAM_FILE=<file>  local wanxiang-lts-zh-hans.gram
#   LIBRIME_SRC=<dir>          existing librime checkout with submodules (read-only)
#   BOOST_TARBALL=<file>       already downloaded boost source tarball
#   MIN_WEIGHT=<n>             dictionary minimum frequency (default 30)
#   GRAM_TARGET_MB=<mb>        target pruned .gram size in MB (default 20)
#   NEXT_MIN_SCORE=<n>         next-word pruning threshold, for tuning
#   JOBS=<n>                   parallel build jobs
set -euo pipefail

ios=$(cd "$(dirname "$0")/.." && pwd)
src=$ios/Vendor/pinyin-data-src
out=$ios/Vendor/pinyin-data
# Dedicated host tool cache (ignored by git); never touches iOS/Vendor/librime/build/.
host=$ios/Vendor/pinyin-data-host
prefix=$host/prefix
cache=${CACHE_DIR:-$HOME/.cache/clothtype-pinyin}
min_weight=${MIN_WEIGHT:-30}
gram_target_mb=${GRAM_TARGET_MB:-20}
jobs=${JOBS:-$(sysctl -n hw.ncpu 2>/dev/null || echo 6)}

# Reuse upstream librime/boost/deps pins from iOS/Scripts/build-librime.sh (read-only).
OCTAGRAM_COMMIT=57d18b9f58e5284bd891d559f6bdd16cf60341e9
pins=$(grep -E '^(LIBRIME_COMMIT|BOOST_VERSION|BOOST_SHA256|DEPS)=' "$ios/Scripts/build-librime.sh")
eval "$pins"

wx_commit=f8e0ce2439941447af8611e3a7251c41577b3dcc
lmdg_commit=dbae1415119bd0caf8abeaf2121e24413291ee02
gram_url="https://github.com/amzxyz/rime-wanxiang-data/releases/download/LTS/wanxiang-lts-zh-hans.gram"
gram_sha256=f524299e34277883f36068ec2cd036bac91d16656c39f66279c91408aa0a742b

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

verify() { # sha256 file
  echo "$1  $2" | shasum -a 256 -c - >/dev/null || { echo "checksum mismatch: $2" >&2; exit 1; }
}

fetch_cached() { # url sha256 dest
  local url=$1 sha=$2 dest=$3
  if [[ -f $dest ]]; then
    if echo "$sha  $dest" | shasum -a 256 -c - >/dev/null 2>&1; then
      return 0
    fi
    rm -f "$dest"
  fi
  mkdir -p "$(dirname "$dest")"
  curl -fsSL --retry 3 -o "$dest.part" "$url"
  mv "$dest.part" "$dest"
  verify "$sha" "$dest"
}

fetch_octagram() { # <dir>
  local d=$1
  if [[ ! -d $d/.git ]]; then
    mkdir -p "$(dirname "$d")"
    git clone --filter=blob:none https://github.com/lotem/librime-octagram.git "$d"
  fi
  if ! git -C "$d" cat-file -e "$OCTAGRAM_COMMIT^{commit}" 2>/dev/null; then
    git -C "$d" fetch origin "$OCTAGRAM_COMMIT"
  fi
  git -C "$d" checkout -q "$OCTAGRAM_COMMIT"
  [[ $(git -C "$d" rev-parse HEAD) == "$OCTAGRAM_COMMIT" ]] ||
    { echo "$d is not at $OCTAGRAM_COMMIT" >&2; exit 1; }
}

ensure_host_sources() {
  local src_dir=${LIBRIME_SRC:-$host/src/librime}
  if [[ -z ${LIBRIME_SRC:-} && ! -d $src_dir/.git ]]; then
    mkdir -p "$host/src"
    git clone --filter=blob:none https://github.com/rime/librime.git "$src_dir"
  fi
  if [[ -z ${LIBRIME_SRC:-} ]]; then
    git -C "$src_dir" checkout -q "$LIBRIME_COMMIT"
    git -C "$src_dir" submodule update --init "${DEPS[@]/#/deps/}"
  fi
  [[ $(git -C "$src_dir" rev-parse HEAD) == "$LIBRIME_COMMIT" ]] ||
    { echo "$src_dir is not at $LIBRIME_COMMIT" >&2; exit 1; }

  if [[ -z ${LIBRIME_SRC:-} ]]; then
    fetch_octagram "$src_dir/plugins/octagram"
    HOST_RIME_SRC=$src_dir
  else
    # Never write into a caller-supplied (potentially read-only) LIBRIME_SRC.
    if [[ -d $src_dir/plugins/octagram/.git ]] &&
      [[ $(git -C "$src_dir/plugins/octagram" rev-parse HEAD 2>/dev/null || true) == "$OCTAGRAM_COMMIT" ]]; then
      HOST_RIME_SRC=$src_dir
    else
      local octagram_src=$host/src/librime-octagram
      fetch_octagram "$octagram_src"
      HOST_RIME_SRC=$host/src/librime-staged
      rm -rf "$HOST_RIME_SRC"
      mkdir -p "$HOST_RIME_SRC/plugins"
      local entry name
      for entry in "$src_dir"/* "$src_dir"/.[!.]* "$src_dir"/..?*; do
        [[ -e $entry ]] || continue
        name=$(basename "$entry")
        [[ $name == plugins ]] && continue
        ln -s "$entry" "$HOST_RIME_SRC/$name"
      done
      for entry in "$src_dir/plugins"/*; do
        [[ -e $entry ]] || continue
        name=$(basename "$entry")
        [[ $name == octagram ]] && continue
        ln -s "$entry" "$HOST_RIME_SRC/plugins/$name"
      done
      ln -s "$octagram_src" "$HOST_RIME_SRC/plugins/octagram"
    fi
  fi
  HOST_BASE_SRC=$src_dir

  local boost_name=boost_${BOOST_VERSION//./_}
  HOST_BOOST_DIR=$host/src/$boost_name
  if [[ ! -f $HOST_BOOST_DIR/boost/version.hpp ]]; then
    mkdir -p "$host/src"
    local tarball=${BOOST_TARBALL:-$host/src/$boost_name.tar.gz}
    if [[ ! -f $tarball ]]; then
      curl -fL -o "$tarball.part" "https://archives.boost.io/release/$BOOST_VERSION/source/$boost_name.tar.gz"
      mv "$tarball.part" "$tarball"
    fi
    verify "$BOOST_SHA256" "$tarball"
    tar -xzf "$tarball" -C "$host/src" "$boost_name/boost"
  fi
}

ensure_host_tools() {
  mkdir -p "$prefix/lib" "$prefix/include/opencc" "$host/include" "$host/bin"

  local need_opencc=0 need_rime=0 need_headers=0
  [[ -x $host/bin/opencc_dict ]] || need_opencc=1
  [[ -x $host/rime/bin/rime_deployer && -f $host/rime/lib/librime.1.dylib ]] || need_rime=1
  [[ -f $host/include/rime_api.h && -f $host/include/darts.h ]] || need_headers=1

  if [[ $need_opencc -eq 1 || $need_rime -eq 1 || $need_headers -eq 1 ]]; then
    ensure_host_sources
    local gen=()
    if command -v ninja >/dev/null 2>&1; then
      gen=(-G Ninja)
    fi

    if [[ $need_opencc -eq 1 ]]; then
      local common=("${gen[@]}" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix"
        -DCMAKE_PREFIX_PATH="$prefix" -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POLICY_VERSION_MINIMUM=3.5
        -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF)
      [[ -f $prefix/lib/libleveldb.a ]] || {
        cmake -S "$HOST_BASE_SRC/deps/leveldb" -B "$host/leveldb" "${common[@]}" \
          -DLEVELDB_BUILD_TESTS=OFF -DLEVELDB_BUILD_BENCHMARKS=OFF
        cmake --build "$host/leveldb" --target install -j "$jobs"
      }
      [[ -f $prefix/lib/libmarisa.a ]] || {
        cmake -S "$HOST_BASE_SRC/deps/marisa-trie" -B "$host/marisa" "${common[@]}" -DENABLE_TOOLS=OFF
        cmake --build "$host/marisa" --target install -j "$jobs"
      }
      [[ -f $prefix/lib/libyaml-cpp.a ]] || {
        cmake -S "$HOST_BASE_SRC/deps/yaml-cpp" -B "$host/yaml-cpp" "${common[@]}" \
          -DYAML_CPP_BUILD_CONTRIB=OFF -DYAML_CPP_BUILD_TESTS=OFF -DYAML_CPP_BUILD_TOOLS=OFF
        cmake --build "$host/yaml-cpp" --target install -j "$jobs"
      }
      cmake -S "$HOST_BASE_SRC/deps/opencc" -B "$host/opencc" "${common[@]}" \
        -DCMAKE_C_FLAGS="-I$prefix/include" -DCMAKE_CXX_FLAGS="-I$prefix/include" \
        -DUSE_SYSTEM_MARISA=ON -DOPENCC_ENABLE_INSTALL=OFF \
        -DSHARE_INSTALL_PREFIX=/usr/share -DLIB_INSTALL_DIR=/usr/lib
      cmake --build "$host/opencc" --target libopencc opencc_dict -j "$jobs"
      cp "$host/opencc/src/libopencc.a" "$prefix/lib/"
      cp "$HOST_BASE_SRC"/deps/opencc/src/*.{h,hpp} "$host/opencc/src/Opencc_Export.h" "$prefix/include/opencc/"
      cp "$host/opencc/src/tools/opencc_dict" "$host/bin/"
    fi

    if [[ $need_rime -eq 1 ]]; then
      cmake -S "$HOST_RIME_SRC" -B "$host/rime" "${gen[@]}" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_PREFIX_PATH="$prefix" -DCMAKE_POLICY_DEFAULT_CMP0167=OLD \
        -DBoost_INCLUDE_DIR="$HOST_BOOST_DIR" \
        -DBUILD_STATIC=ON -DBUILD_SHARED_LIBS=ON -DBUILD_MERGED_PLUGINS=ON \
        -DBUILD_TEST=OFF -DBUILD_DATA=OFF -DBUILD_SAMPLE=OFF -DBUILD_TOOLS=ON \
        -DENABLE_LOGGING=OFF -DENABLE_EXTERNAL_PLUGINS=OFF
      cmake --build "$host/rime" --target rime rime_deployer -j "$jobs"
    fi

    cp "$HOST_BASE_SRC/src/rime_api.h" "$HOST_BASE_SRC/include/darts.h" "$host/include/"
  fi

  if [[ ! -x $host/bin/prune_gram || $ios/Scripts/prune_gram.cc -nt $host/bin/prune_gram ]]; then
    clang++ -std=c++17 -O2 -Wall -Wextra -I "$host/include" \
      "$ios/Scripts/prune_gram.cc" -o "$host/bin/prune_gram"
  fi

  if [[ ! -x $host/bin/pinyin-tool || $ios/Scripts/pinyin-tool.c -nt $host/bin/pinyin-tool ]]; then
    clang -O2 -Wall -I "$host/include" "$ios/Scripts/pinyin-tool.c" \
      "$host/rime/lib/librime.1.dylib" -Wl,-rpath,"$host/rime/lib" -o "$host/bin/pinyin-tool"
  fi
}

fetch_dicts() {
  mkdir -p "$cache/dicts" "$cache/opencc/wanxiang"
  local file sha
  while read -r file sha; do
    if [[ -n ${WANXIANG_SRC:-} && -f $WANXIANG_SRC/dicts/$file ]]; then
      cp "$WANXIANG_SRC/dicts/$file" "$cache/dicts/$file"
      verify "$sha" "$cache/dicts/$file"
    else
      fetch_cached "https://raw.githubusercontent.com/amzxyz/RIME-LMDG/$lmdg_commit/dicts/$file" \
        "$sha" "$cache/dicts/$file"
    fi
  done <<'DICTS'
zi.dict.yaml      72d19be950e11a71688b1991534f35ddc9a56fcbf6692baa7524cdf8be478777
jichu.dict.yaml   e1d84fc8c7c75a4a09b82f881821e4778810d93b39f6b79c2e59bce3be669487
duoyin.dict.yaml  bc235e76d07ae40c1363fe145d51b272e4ed79b5045bf221a4cbf0cf4d3599b7
cuoyin.dict.yaml  cdf3acd5626cf67a0fb255b1017a85064e0c395f08a778a76cc0b3087df7babb
diming.dict.yaml  5a203fd5924dbc6cdf84087a68cb7d50de12a4a33af094c0c460db5847b1f29c
mingren.dict.yaml a0b986fe792a0b4224aa07a941d801d18cc1ec25daa63782848ae5b21c8dacbb
yiren.dict.yaml   69b28543fe08526f1ddb6b2a0bfc5a4fb24cf1540748acfe357bb74b3df3ab17
mixed.dict.yaml   7985fcbb897da478c0a5836be464a0ec411bc5181ef6858df0876016de6e69cd
yixue.dict.yaml   beb4ecf14eee281594b989221e4c3b166a7f39fa3df8436283393cc692b4d037
yaopin.dict.yaml  0eeb3636b3fa59fc274d4a9713ce588511baabf215bff71c5fb096e90f9c59aa
fangyan.dict.yaml 2c7abc838556c622ccb7dc7f7fa62cacc3292982b5f116cf18f7d5a634f09a04
taifeng.dict.yaml 2d90ab6866a54207c1be91c6661cf3fc8355da3464815b46d74488e6e3b9b23b
DICTS

  # Emoji only — no Traditional Chinese tables.
  while read -r file sha; do
    if [[ -n ${WANXIANG_SRC:-} && -f $WANXIANG_SRC/opencc/$file ]]; then
      mkdir -p "$cache/opencc/$(dirname "$file")"
      cp "$WANXIANG_SRC/opencc/$file" "$cache/opencc/$file"
      verify "$sha" "$cache/opencc/$file"
    else
      fetch_cached "https://raw.githubusercontent.com/amzxyz/rime_wanxiang/$wx_commit/opencc/$file" \
        "$sha" "$cache/opencc/$file"
    fi
  done <<'OPENCC'
wanxiang/emoji.txt 5acd5e50c9ae18c970bac6313448cca8fd26dbdf288aebdf3101c06c27ec8353
OPENCC
}

build_gram() {
  local gram_src=${WANXIANG_GRAM_FILE:-$cache/wanxiang-lts-zh-hans.gram}
  if [[ -z ${WANXIANG_GRAM_FILE:-} ]]; then
    fetch_cached "$gram_url" "$gram_sha256" "$gram_src"
  else
    [[ -f $gram_src ]] || { echo "WANXIANG_GRAM_FILE not found: $gram_src" >&2; exit 1; }
  fi
  mkdir -p "$out"
  echo "== Pruning grammar model -> $out/wanxiang.gram (target ${gram_target_mb} MB)"
  "$host/bin/prune_gram" prune "$gram_src" "$out/wanxiang.gram" --stratified-mb "$gram_target_mb"
  "$host/bin/prune_gram" verify "$out/wanxiang.gram" \
    今天 天气 不 在意 人工 智能 大 模型 低空 经济 情绪 价值
}

build_opencc() {
  local dest=$out/opencc
  rm -rf "$dest"
  mkdir -p "$dest/wanxiang"
  echo "== Compiling OpenCC Emoji .ocd2 dictionary (no Traditional Chinese)"
  "$host/bin/opencc_dict" -i "$cache/opencc/wanxiang/emoji.txt" \
    -o "$dest/wanxiang/emoji.ocd2" -f text -t ocd2
  cat >"$dest/wanxiang_emoji.json" <<'JSON'
{
  "name": "Emoji",
  "segmentation": {
    "type": "mmseg",
    "dict": {
      "type": "ocd2",
      "file": "wanxiang/emoji.ocd2"
    }
  },
  "conversion_chain": [
    {
      "dict": {
        "type": "ocd2",
        "file": "wanxiang/emoji.ocd2"
      }
    }
  ]
}
JSON
}

verify_no_traditional() {
  local forbidden=(
    "$out/opencc/wanxiang_s2t.json"
    "$out/opencc/wanxiang/STCharacters.ocd2"
    "$out/opencc/wanxiang/STPhrases.ocd2"
  )
  local f
  for f in "${forbidden[@]}"; do
    if [[ -e $f ]]; then
      echo "ERROR: forbidden Traditional Chinese file found: $f" >&2
      return 1
    fi
  done
  [[ -f $out/opencc/wanxiang_emoji.json && -f $out/opencc/wanxiang/emoji.ocd2 ]] || {
    echo "ERROR: missing OpenCC Emoji files under $out/opencc/" >&2
    return 1
  }
}

generate_schemas() { # destination dir
  python3 -I - "$src" "$1" <<'PY'
import itertools, sys
src, out = sys.argv[1:]
read = lambda name: open(f"{src}/{name}", encoding="utf-8").read()
base, default = read("clothtype_pinyin.schema.yaml"), read("default.yaml")

def swap(text, old, new):
    assert text.count(old) == 1, f"expected exactly one {old!r}"
    return text.replace(old, new)

# 5-step fuzz downranking (1/32 weight): exact spellings always outrank fuzzy matches.
# 8-step fuzz (1/256) for adjacent vowel swaps so high-frequency swaps (e.g. guo -> gou)
# never displace common exact candidates (e.g. 购/构/狗).
STEPS = 5
TYPO_STEPS = 8
def ranked_below(rule, steps=STEPS):
    _, pattern, replacement, _ = rule.split("/")
    return ([f"fuzz/{pattern}/{replacement}_/"] + ["fuzz/(_+)/${1}_/"] * (steps - 1)
            + [f"erase/^[^_]*_{{1,{steps - 1}}}[^_]*$/", "xform/_+//"])

FUZZY_ORDER = ("z", "n", "l", "f", "r")
FUZZY = {
    "z": [r"fuzz/^([zcs])h/$1/", r"fuzz/^([zcs])([^h])/$1h${2}/"],  # z/zh c/ch s/sh
    "n": [r"fuzz/([aei])ng$/$1n/", r"fuzz/([aei])n$/$1ng/"],      # an/ang en/eng in/ing
    "l": [r"fuzz/^n/l/", r"fuzz/^l/n/"],                          # n/l
    "f": [r"fuzz/^f/h/", r"fuzz/^h/f/"],                          # f/h
    "r": [r"fuzz/^r/l/", r"fuzz/^l/r/"],                          # r/l
}

FULL_TYPO = [
    "derive/ng$/gn/",
    *ranked_below("fuzz/ao$/oa/", TYPO_STEPS),
    *ranked_below("fuzz/oa$/ao/", TYPO_STEPS),
    *ranked_below("fuzz/ai$/ia/", TYPO_STEPS),
    *ranked_below("fuzz/ia$/ai/", TYPO_STEPS),
    *ranked_below("fuzz/ei$/ie/", TYPO_STEPS),
    *ranked_below("fuzz/ie$/ei/", TYPO_STEPS),
    *ranked_below("fuzz/ui$/iu/", TYPO_STEPS),
    *ranked_below("fuzz/iu$/ui/", TYPO_STEPS),
    *ranked_below("fuzz/ou$/uo/", TYPO_STEPS),
    *ranked_below("fuzz/uo$/ou/", TYPO_STEPS),
]

FULL_ABBREV = [
    "abbrev/^([a-z]).+$/$1/",
    "abbrev/^([zcs]h).+$/$1/",
]

# Nine-key (T9) digit derivation rules.
T9_KEYS, T9_GROUPS = "23456789", "abc def ghi jkl mno pqrs tuv wxyz".split()
T9_RULES = ["derive/^(.+)$/#$1/"]
for _ in range(6):
    T9_RULES += [f"xform/^#([2-9]*)[{group}]/#${{1}}{digit}/" for digit, group in zip(T9_KEYS, T9_GROUPS)]
T9_RULES.append("xform/^#//")

# Double-pinyin algebra rules (toneless; run after FUZZY rules).
SP_XIAOHE = [
    "xform/^([jqxy])u$/$1v/",
    "xform/^([aoe])(ng)?$/$1$1$2/",
    "xform/iu$/Ⓠ/",
    "xform/(.)ei$/$1Ⓦ/",
    "xform/uan$/Ⓡ/",
    "xform/[uv]e$/Ⓣ/",
    "xform/un$/Ⓨ/",
    "xform/^sh/Ⓤ/",
    "xform/^ch/Ⓘ/",
    "xform/^zh/Ⓥ/",
    "xform/uo$/Ⓞ/",
    "xform/ie$/Ⓟ/",
    "xform/(.)i?ong$/$1Ⓢ/",
    "xform/(ing|uai)$/Ⓚ/",
    "xform/(.)ai$/$1Ⓓ/",
    "xform/(.)eng$/$1Ⓖ/",
    "xform/(.)en$/$1Ⓕ/",
    "xform/[iu]ang$/Ⓛ/",
    "xform/(.)ang$/$1Ⓗ/",
    "xform/ian$/Ⓜ/",
    "xform/(.)an$/$1Ⓙ/",
    "xform/(.)ou$/$1Ⓩ/",
    "xform/[iu]a$/Ⓧ/",
    "xform/iao$/Ⓝ/",
    "xform/(.)ao$/$1Ⓒ/",
    "xform/ui$/Ⓥ/",
    "xform/in$/Ⓑ/",
    "xlit/ⓆⓌⓇⓉⓎⓊⒾⓄⓅⓈⒹⒻⒼⒽⒿⓀⓁⓏⓍⒸⓋⒷⓃⓂ/qwrtyuiopsdfghjklzxcvbnm/",
]

SP_ZRM = [
    "xform/^([jqxy])u$/$1v/",
    "xform/^([aoe])(ng)?$/$1$1$2/",
    "xform/iu$/Ⓠ/",
    "xform/[iu]a$/Ⓦ/",
    "xform/[uv]an$/Ⓡ/",
    "xform/[uv]e$/Ⓣ/",
    "xform/(ing|uai)$/Ⓨ/",
    "xform/^sh/Ⓤ/",
    "xform/^ch/Ⓘ/",
    "xform/^zh/Ⓥ/",
    "xform/uo$/Ⓞ/",
    "xform/[uv]n$/Ⓟ/",
    "xform/(.)i?ong$/$1Ⓢ/",
    "xform/[iu]ang$/Ⓓ/",
    "xform/(.)en$/$1Ⓕ/",
    "xform/(.)eng$/$1Ⓖ/",
    "xform/(.)ang$/$1Ⓗ/",
    "xform/ian$/Ⓜ/",
    "xform/(.)an$/$1Ⓙ/",
    "xform/iao$/Ⓒ/",
    "xform/(.)ao$/$1Ⓚ/",
    "xform/(.)ai$/$1Ⓛ/",
    "xform/(.)ei$/$1Ⓩ/",
    "xform/ie$/Ⓧ/",
    "xform/ui$/Ⓥ/",
    "xform/(.)ou$/$1Ⓑ/",
    "xform/in$/Ⓝ/",
    "xlit/ⓆⓌⓇⓉⓎⓊⒾⓄⓅⓈⒹⒻⒼⒽⓂⒿⒸⓀⓁⓏⓍⓋⒷⓃ/qwrtyuiopsdfghmjcklzxvbn/",
]

SP_MS_SOGOU_COMMON = [
    "xform/^([jqxy])u$/$1v/",
    "xform/^([aoe].*)$/o$1/",
    "xform/iu$/Ⓠ/",
    "xform/[iu]a$/Ⓦ/",
    "xform/(?:er|[uv]an)$/Ⓡ/",
    "xform/[uv]e$/Ⓣ/",
    "xform/(?:v|uai)$/Ⓨ/",
    "xform/^sh/Ⓤ/",
    "xform/^ch/Ⓘ/",
    "xform/^zh/Ⓥ/",
    "xform/uo$/Ⓞ/",
    "xform/[uv]n$/Ⓟ/",
    "xform/(.)i?ong$/$1Ⓢ/",
    "xform/[iu]ang$/Ⓓ/",
    "xform/(.)en$/$1Ⓕ/",
    "xform/(.)eng$/$1Ⓖ/",
    "xform/(.)ang$/$1Ⓗ/",
    "xform/ian$/Ⓜ/",
    "xform/(.)an$/$1Ⓙ/",
    "xform/iao$/Ⓒ/",
    "xform/(.)ao$/$1Ⓚ/",
    "xform/(.)ai$/$1Ⓛ/",
    "xform/(.)ei$/$1Ⓩ/",
    "xform/ie$/Ⓧ/",
    "xform/ui$/Ⓥ/",
]

SP_MS_TAIL = [
    "derive/Ⓣ$/Ⓥ/",
    "xform/(.)ou$/$1Ⓑ/",
    "xform/in$/Ⓝ/",
    "xform/ing$/;/",
    "xlit/ⓆⓌⓇⓉⓎⓊⒾⓄⓅⓈⒹⒻⒼⒽⓂⒿⒸⓀⓁⓏⓍⓋⒷⓃ/qwrtyuiopsdfghmjcklzxvbn/",
]

SP_SOGOU_TAIL = [
    "xform/(.)ou$/$1Ⓑ/",
    "xform/in$/Ⓝ/",
    "xform/ing$/;/",
    "xlit/ⓆⓌⓇⓉⓎⓊⒾⓄⓅⓈⒹⒻⒼⒽⓂⒿⒸⓀⓁⓏⓍⓋⒷⓃ/qwrtyuiopsdfghmjcklzxvbn/",
]

SP_SCHEMES = {
    "xiaohe": ("zyxwvutsrqponmlkjihgfedcba", SP_XIAOHE),
    "zrm":    ("zyxwvutsrqponmlkjihgfedcba", SP_ZRM),
    "ms":     ("zyxwvutsrqponmlkjihgfedcba;", SP_MS_SOGOU_COMMON + SP_MS_TAIL),
    "sogou":  ("zyxwvutsrqponmlkjihgfedcba;", SP_MS_SOGOU_COMMON + SP_SOGOU_TAIL),
}

def fmt_rules(rules):
    return "".join(f"    - {line}\n" for line in rules)

def variants(name, text):
    return (name, text), (name + "_private", swap(text, "enable_user_dict: true", "enable_user_dict: false"))

fuzzy_combos = []
for r in range(len(FUZZY_ORDER) + 1):
    for combo in itertools.combinations(FUZZY_ORDER, r):
        fuzzy_combos.append("".join(combo))
assert len(fuzzy_combos) == 32

listed = []
for fuzzy in fuzzy_combos:
    suffix = "_" + fuzzy if fuzzy else ""
    fuzzy_rules = [line for ch in fuzzy for rule in FUZZY[ch] for line in ranked_below(rule)]

    # 1. Full pinyin
    fp_id = "clothtype_pinyin" + suffix
    fp = swap(base, "    # FUZZY\n", fmt_rules(fuzzy_rules))
    fp = swap(fp, "    # TYPO\n", fmt_rules(FULL_TYPO))
    fp = swap(fp, "    # ABBREV\n", fmt_rules(FULL_ABBREV))
    fp = swap(fp, "  dictionary: clothtype_pinyin\n", f"  dictionary: clothtype_pinyin\n  prism: {fp_id}\n")
    for name, text in variants(fp_id, fp):
        text = swap(text, "schema_id: clothtype_pinyin\n", f"schema_id: {name}\n")
        open(f"{out}/{name}.schema.yaml", "w", encoding="utf-8").write(text)
        listed.append(f"  - schema: {name}\n")

    # 2. Nine-key (T9)
    t9_id = "clothtype_t9" + suffix
    t9 = swap(base, "  alphabet: zyxwvutsrqponmlkjihgfedcba\n", "  alphabet: zyxwvutsrqponmlkjihgfedcba23456789\n")
    t9 = swap(t9, "    # FUZZY\n", fmt_rules(fuzzy_rules))
    t9 = swap(t9, "    # TYPO\n", "")
    t9 = swap(t9, "    # ABBREV\n", fmt_rules(FULL_ABBREV + T9_RULES))
    t9 = swap(t9, "  dictionary: clothtype_pinyin\n",
              f"  dictionary: clothtype_pinyin\n  prism: {t9_id}\n  spelling_hints: 50\n  always_show_comments: true\n")
    for name, text in variants(t9_id, t9):
        text = swap(text, "schema_id: clothtype_pinyin\n", f"schema_id: {name}\n")
        open(f"{out}/{name}.schema.yaml", "w", encoding="utf-8").write(text)
        listed.append(f"  - schema: {name}\n")

    # 3. 4 double-pinyin layouts
    for sp_key, (alpha, sp_rules) in SP_SCHEMES.items():
        sp_id = f"clothtype_sp_{sp_key}{suffix}"
        sp = swap(base, "  alphabet: zyxwvutsrqponmlkjihgfedcba\n", f"  alphabet: {alpha}\n")
        sp = swap(sp, "    # FUZZY\n", fmt_rules(fuzzy_rules))
        sp = swap(sp, "    # TYPO\n", fmt_rules(sp_rules))
        sp = swap(sp, "    # ABBREV\n", "")
        sp = swap(sp, "  dictionary: clothtype_pinyin\n", f"  dictionary: clothtype_pinyin\n  prism: {sp_id}\n")
        for name, text in variants(sp_id, sp):
            text = swap(text, "schema_id: clothtype_pinyin\n", f"schema_id: {name}\n")
            open(f"{out}/{name}.schema.yaml", "w", encoding="utf-8").write(text)
            listed.append(f"  - schema: {name}\n")

assert len(listed) == 384, f"expected 384 schemas, got {len(listed)}"
default = swap(default, "  - schema: clothtype_pinyin\n", "".join(listed))
open(f"{out}/default.yaml", "w", encoding="utf-8").write(default)
print(f"generated {len(listed)} schemas (192 unique prisms)")
PY
}

deploy_parallel() { # data dir holding yaml + dict -> compiles build/
  local d=$1
  mkdir -p "$d/build"
  # Step 1: compile clothtype_pinyin.table.bin ONCE using a minimal single-schema directory.
  local seed=$work/seed
  mkdir -p "$seed/build"
  cat >"$seed/default.yaml" <<'YAML'
config_version: "1"
schema_list:
  - schema: clothtype_pinyin
YAML
  cp "$d/clothtype_pinyin.schema.yaml" "$d/clothtype_pinyin.dict.yaml" "$seed/"
  echo "== Compiling shared dictionary table (min_weight=$min_weight)"
  DYLD_LIBRARY_PATH="$host/rime/lib" "$host/rime/bin/rime_deployer" \
    --build "$seed" "$seed" "$seed/build" >"$work/deploy-seed.log" 2>&1 || { cat "$work/deploy-seed.log" >&2; exit 1; }
  ! grep -q '^E' "$work/deploy-seed.log" || { cat "$work/deploy-seed.log" >&2; exit 1; }
  cp "$seed/build/clothtype_pinyin.table.bin" "$seed/build/clothtype_pinyin.reverse.bin" "$d/build/"
  cp "$seed/build/clothtype_pinyin.schema.yaml" "$seed/build/clothtype_pinyin.prism.bin" "$d/build/"

  # Step 2: compile all 6 layout groups in parallel, reusing the prebuilt table.bin.
  echo "== Compiling 384 schemas / 192 prisms in 6 parallel shards"
  local groups=(
    "clothtype_pinyin"
    "clothtype_t9"
    "clothtype_sp_xiaohe"
    "clothtype_sp_zrm"
    "clothtype_sp_ms"
    "clothtype_sp_sogou"
  )
  local pids=() g
  for g in "${groups[@]}"; do
    (
      local sd="$work/shard-$g"
      mkdir -p "$sd/build"
      cp "$d/build/clothtype_pinyin.table.bin" "$d/build/clothtype_pinyin.reverse.bin" "$sd/build/"
      ln -s "$d/clothtype_pinyin.dict.yaml" "$sd/clothtype_pinyin.dict.yaml"
      python3 -I - "$d" "$sd" "$g" <<'PY'
import glob, os, shutil, sys
d, sd, prefix = sys.argv[1:]
schemas = sorted(os.path.basename(p) for p in glob.glob(f"{d}/{prefix}*.schema.yaml"))
with open(f"{sd}/default.yaml", "w", encoding="utf-8") as f:
    f.write('config_version: "1"\nschema_list:\n')
    for s in schemas:
        sid = s[:-len(".schema.yaml")]
        if sid == prefix or sid.startswith(prefix + "_"):
            shutil.copy2(f"{d}/{s}", f"{sd}/{s}")
            f.write(f"  - schema: {sid}\n")
PY
      DYLD_LIBRARY_PATH="$host/rime/lib" "$host/rime/bin/rime_deployer" \
        --build "$sd" "$sd" "$sd/build" >"$work/deploy-$g.log" 2>&1 || { cat "$work/deploy-$g.log" >&2; exit 1; }
      ! grep -q '^E' "$work/deploy-$g.log" || { cat "$work/deploy-$g.log" >&2; exit 1; }
      cp "$sd/build/"*.schema.yaml "$sd/build/"*.prism.bin "$d/build/"
    ) &
    pids+=($!)
  done
  local fail=0 pid
  for pid in "${pids[@]}"; do wait "$pid" || fail=1; done
  [[ $fail -eq 0 ]] || exit 1

  # Step 3: deploy default.yaml alone into $d/build/default.yaml
  local defd="$work/def"
  mkdir -p "$defd/build"
  cp "$d/default.yaml" "$defd/"
  cp "$d/build/"*.schema.yaml "$defd/build/"
  DYLD_LIBRARY_PATH="$host/rime/lib" "$host/rime/bin/rime_deployer" \
    --compile "$defd/default.yaml" "$defd" "$defd/build" >"$work/deploy-def.log" 2>&1 || true
  cp "$d/default.yaml" "$d/build/default.yaml"
}

build_next() {
  mkdir -p "$out"
  echo "== Building next.sqlite"
  python3 -I "$ios/Scripts/pinyin_dict.py" next "$cache/dicts" "$out/next.sqlite"
}

report_sizes() {
  echo "== Artifact sizes in $out"
  ls -lh "$out/wanxiang.gram" "$out/next.sqlite" "$out/build/clothtype_pinyin.table.bin"
  echo -n "opencc/: "; du -sh "$out/opencc"
  echo -n "all *.prism.bin (192): "; (cd "$out/build" && du -ch *.prism.bin | tail -n 1)
  echo -n "all *.schema.yaml (384): "; (cd "$out/build" && du -ch *.schema.yaml | tail -n 1)
  echo -n "TOTAL iOS/Vendor/pinyin-data: "; du -sh "$out"
}

build_all() {
  ensure_host_tools
  fetch_dicts
  rm -rf "$out"
  mkdir -p "$out/build"

  local d=$work/data
  mkdir -p "$d"
  generate_schemas "$d"
  echo "== Merging Wanxiang dictionaries (min_weight=$min_weight)"
  python3 -I "$ios/Scripts/pinyin_dict.py" build "$cache/dicts" "$min_weight" "$d/clothtype_pinyin.dict.yaml"
  deploy_parallel "$d"

  cp "$d/build/default.yaml" "$d/build/"*.schema.yaml "$d/build/"*.prism.bin \
    "$d/build/clothtype_pinyin.table.bin" "$out/build/"
  build_opencc
  verify_no_traditional
  build_gram
  build_next
  report_sizes
}

run_check() {
  ensure_host_tools
  [[ -d $out/build && -f $out/wanxiang.gram && -d $out/opencc ]] || build_all

  local status=0
  verify_no_traditional || status=1

  local u_gram=$work/user-gram u_nogram=$work/user-nogram
  mkdir -p "$u_gram" "$u_nogram"

  # Lightweight symlinked copy without wanxiang.gram for A/B comparison.
  local nogram=$work/data-nogram
  mkdir -p "$nogram"
  ln -s "$out/build" "$nogram/build"
  ln -s "$out/opencc" "$nogram/opencc"
  ln -s "$out/next.sqlite" "$nogram/next.sqlite"

  echo "== A/B: check.tsv (WITHOUT .gram)"
  "$host/bin/pinyin-tool" check "$nogram" "$u_nogram" "$src/check.tsv" clothtype_pinyin || status=1
  echo "== A/B: check.tsv (WITH pruned wanxiang.gram)"
  "$host/bin/pinyin-tool" check "$out" "$u_gram" "$src/check.tsv" clothtype_pinyin || status=1

  echo "== A/B: check-extended.tsv (WITHOUT .gram)"
  "$host/bin/pinyin-tool" check "$nogram" "$u_nogram" "$src/check-extended.tsv" clothtype_pinyin || status=1
  echo "== A/B: check-extended.tsv (WITH pruned wanxiang.gram)"
  "$host/bin/pinyin-tool" check "$out" "$u_gram" "$src/check-extended.tsv" clothtype_pinyin || status=1

  echo "== Feature checks (emoji, no trad, T9 comments, 4 double-pinyin, fuzzy f/h & r/l, rare chars, typo, 384 schemas)"
  "$host/bin/pinyin-tool" features "$out" "$u_gram" || status=1

  echo "== variants.tsv regression"
  "$host/bin/pinyin-tool" cases "$out" "$u_gram" "$src/variants.tsv" || status=1

  [[ ! -e $u_gram/build ]] || { echo "ERROR: librime compiled data at runtime!" >&2; status=1; }
  [[ ! -e $u_nogram/build ]] || { echo "ERROR: librime compiled data at runtime!" >&2; status=1; }
  exit $status
}

case ${1:-} in
  '') build_all ;;
  --check) run_check ;;
  --next) fetch_dicts; build_next ;;
  --check-next)
    [[ -f $out/next.sqlite ]] || { fetch_dicts; build_next; }
    python3 -I "$ios/Scripts/pinyin_dict.py" next-check "$out/next.sqlite" "$src/next-check.tsv"
    ;;
  --check-touch)
    ensure_host_tools
    [[ -d $out/build ]] || build_all
    touch_part() {
      mkdir "$work/touch-$1-$2"
      "$host/bin/pinyin-tool" touch "$out" "$work/touch-$1-$2" "$src/check.tsv" \
        "$ios/Shared/Core/EnglishMix.swift" "$1" "$2"
    }
    pids=()
    for p in 0.35 1.0; do
      for part in mishits correct prefixes; do
        touch_part "$part" "$p" >"$work/$part-$p.txt" & pids+=($!)
      done
    done
    for pid in "${pids[@]}"; do wait "$pid"; done
    for p in 0.35 1.0; do cat "$work/mishits-$p.txt" "$work/correct-$p.txt" "$work/prefixes-$p.txt"; done
    for p in 0.35 1.0; do touch_part latency "$p"; done
    ;;
  --gram-only) ensure_host_tools; build_gram ;;
  *) echo "usage: $0 [--check|--next|--check-next|--check-touch|--gram-only]" >&2; exit 2 ;;
esac
