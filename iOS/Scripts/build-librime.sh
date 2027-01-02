#!/bin/bash
# Builds iOS/Vendor/librime/librime.xcframework (static, deps merged) from source.
# Needs Xcode, cmake >= 3.25, git, curl. No prebuilt librime binaries are used.
#   LIBRIME_SRC=<dir>    existing librime checkout with submodules (read only)
#   BOOST_TARBALL=<file> already downloaded boost source tarball
#   JOBS=<n>             total compile jobs (default 8)
set -euo pipefail

LIBRIME_COMMIT=49c36d6d1b637962900ac0be4e9fc78b5c09ef33   # 1.19.0
LIBRIME_OCTAGRAM_COMMIT=57d18b9f58e5284bd891d559f6bdd16cf60341e9
BOOST_VERSION=1.92.0                                      # from librime/action-versions.sh
BOOST_SHA256=c4a3b310ddd2472416e091067166b0713be97c63f38c212c484ada022fd296ce
IOS_MIN=16.0
DEPS=(leveldb marisa-trie opencc yaml-cpp)
JOBS=${JOBS:-8}

vendor=$(cd "$(dirname "$0")/.." && pwd)/Vendor/librime
work=$vendor/build
out=$vendor/librime.xcframework
mkdir -p "$work"

src=${LIBRIME_SRC:-$work/librime}
if [[ -z ${LIBRIME_SRC:-} && ! -d $src/.git ]]; then
  git clone --filter=blob:none https://github.com/rime/librime.git "$src"
fi
if [[ -z ${LIBRIME_SRC:-} ]]; then
  git -C "$src" checkout -q "$LIBRIME_COMMIT"
  git -C "$src" submodule update --init "${DEPS[@]/#/deps/}"
fi
[[ $(git -C "$src" rev-parse HEAD) == "$LIBRIME_COMMIT" ]] ||
  { echo "$src is not at $LIBRIME_COMMIT" >&2; exit 1; }

# Pin lotem/librime-octagram (BSD-3-Clause) and merge it statically into librime.a.
fetch_octagram() { # <dir>
  local d=$1
  if [[ ! -d $d/.git ]]; then
    mkdir -p "$(dirname "$d")"
    git clone --filter=blob:none https://github.com/lotem/librime-octagram.git "$d"
  fi
  if ! git -C "$d" cat-file -e "$LIBRIME_OCTAGRAM_COMMIT^{commit}" 2>/dev/null; then
    git -C "$d" fetch origin "$LIBRIME_OCTAGRAM_COMMIT"
  fi
  git -C "$d" checkout -q "$LIBRIME_OCTAGRAM_COMMIT"
  [[ $(git -C "$d" rev-parse HEAD) == "$LIBRIME_OCTAGRAM_COMMIT" ]] ||
    { echo "$d is not at $LIBRIME_OCTAGRAM_COMMIT" >&2; exit 1; }
}

rime_src=$src
if [[ -z ${LIBRIME_SRC:-} ]]; then
  fetch_octagram "$src/plugins/octagram"
else
  # Never write into a caller-supplied (potentially read-only) LIBRIME_SRC.
  if [[ -d $src/plugins/octagram/.git ]] &&
    [[ $(git -C "$src/plugins/octagram" rev-parse HEAD 2>/dev/null || true) == "$LIBRIME_OCTAGRAM_COMMIT" ]]; then
    rime_src=$src
  else
    octagram_src=$work/librime-octagram
    fetch_octagram "$octagram_src"
    rime_src=$work/librime-staged
    rm -rf "$rime_src"
    mkdir -p "$rime_src/plugins"
    for entry in "$src"/* "$src"/.[!.]* "$src"/..?*; do
      [[ -e $entry ]] || continue
      name=$(basename "$entry")
      [[ $name == plugins ]] && continue
      ln -s "$entry" "$rime_src/$name"
    done
    for entry in "$src/plugins"/*; do
      [[ -e $entry ]] || continue
      name=$(basename "$entry")
      [[ $name == octagram ]] && continue
      ln -s "$entry" "$rime_src/plugins/$name"
    done
    ln -s "$octagram_src" "$rime_src/plugins/octagram"
  fi
fi

boost_name=boost_${BOOST_VERSION//./_}
tarball=${BOOST_TARBALL:-$work/$boost_name.tar.gz}
if [[ ! -f $work/$boost_name/boost/version.hpp ]]; then
  if [[ ! -f $tarball ]]; then
    curl -fL -o "$tarball.part" "https://archives.boost.io/release/$BOOST_VERSION/source/$boost_name.tar.gz"
    mv "$tarball.part" "$tarball"
  fi
  echo "$BOOST_SHA256  $tarball" | shasum -a 256 -c -
  # librime 1.19 needs headers only (Boost.Regex is header-only).
  tar -xzf "$tarball" -C "$work" "$boost_name/boost"
fi

# build_slice <sdk> <arch> <jobs> -> $work/<sdk>-<arch>/librime.a
build_slice() {
  local sdk=$1 arch=$2 jobs=$3
  local dir=$work/$1-$2
  local prefix=$dir/prefix
  local flags="-ffile-prefix-map=$src=librime -ffile-prefix-map=$work=build -I$prefix/include"
  rm -rf "$dir"
  mkdir -p "$prefix/include/opencc" "$prefix/lib"

  configure() { # <source> <build> [args...]
    local s=$1 b=$2
    shift 2
    cmake -S "$s" -B "$b" \
      -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$sdk" \
      -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET=$IOS_MIN \
      -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_FLAGS="$flags" -DCMAKE_CXX_FLAGS="$flags" \
      -DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_PREFIX_PATH="$prefix" \
      -DCMAKE_FIND_ROOT_PATH="$prefix" -DCMAKE_MACOSX_BUNDLE=OFF \
      -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF "$@"
  }
  compile() { cmake --build "$1" --parallel "$jobs" "${@:2}"; }

  configure "$src/deps/leveldb" "$dir/leveldb" -DLEVELDB_BUILD_TESTS=OFF -DLEVELDB_BUILD_BENCHMARKS=OFF
  compile "$dir/leveldb" --target install
  configure "$src/deps/marisa-trie" "$dir/marisa" -DENABLE_TOOLS=OFF
  compile "$dir/marisa" --target install
  configure "$src/deps/yaml-cpp" "$dir/yaml-cpp" -DYAML_CPP_BUILD_CONTRIB=OFF \
    -DYAML_CPP_BUILD_TESTS=OFF -DYAML_CPP_BUILD_TOOLS=OFF
  compile "$dir/yaml-cpp" --target install

  # OpenCC: library target only (its tools and data can't be cross-built), so install by hand.
  configure "$src/deps/opencc" "$dir/opencc" -DUSE_SYSTEM_MARISA=ON -DOPENCC_ENABLE_INSTALL=OFF \
    -DSHARE_INSTALL_PREFIX=/usr/share -DLIB_INSTALL_DIR=/usr/lib  # else build paths get compiled in
  compile "$dir/opencc" --target libopencc
  cp "$dir/opencc/src/libopencc.a" "$prefix/lib/"
  cp "$src"/deps/opencc/src/*.{h,hpp} "$dir/opencc/src/Opencc_Export.h" "$prefix/include/opencc/"

  configure "$rime_src" "$dir/rime" -DCMAKE_POLICY_DEFAULT_CMP0167=OLD \
    -DBoost_INCLUDE_DIR="$work/$boost_name" \
    -DBUILD_STATIC=ON -DBUILD_TEST=OFF -DBUILD_DATA=OFF -DBUILD_SAMPLE=OFF \
    -DBUILD_MERGED_PLUGINS=ON -DBUILD_TOOLS=OFF \
    -DENABLE_LOGGING=OFF -DENABLE_EXTERNAL_PLUGINS=OFF
  compile "$dir/rime" --target rime-static

  libtool -static -no_warning_for_no_symbols -o "$dir/librime.a" \
    "$dir/rime/lib/librime.a" "$prefix"/lib/lib{leveldb,marisa,opencc,yaml-cpp}.a
}

# Slices build concurrently, sharing JOBS.
pids=()
i=0
for slice in "iphoneos arm64" "iphonesimulator arm64" "iphonesimulator x86_64"; do
  read -r sdk arch <<<"$slice"
  jobs=$(((JOBS + 2 - i) / 3))
  build_slice "$sdk" "$arch" $((jobs > 0 ? jobs : 1)) >"$work/$sdk-$arch.log" 2>&1 &
  pids+=($!)
  i=$((i + 1))
done
failed=0
for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
((failed == 0)) || { tail -n 30 "$work"/*.log >&2; exit 1; }

mkdir -p "$work/sim" "$work/headers/CRime"
lipo -create "$work"/iphonesimulator-{arm64,x86_64}/librime.a -output "$work/sim/librime.a"
# Headers live in a CRime/ subdirectory so module.modulemap can't collide with another library's.
cp "$src/src/rime_api.h" "$vendor/module.modulemap" "$work/headers/CRime/"
rm -rf "$out"
xcodebuild -create-xcframework \
  -library "$work/iphoneos-arm64/librime.a" -headers "$work/headers" \
  -library "$work/sim/librime.a" -headers "$work/headers" \
  -output "$out"
echo "Built $out"
