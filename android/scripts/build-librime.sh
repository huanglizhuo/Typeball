#!/bin/bash
# Builds android/vendor/librime/{include,lib/arm64-v8a}: librime and its deps as static
# libraries for Android arm64. Same pins and options as iOS/Scripts/build-librime.sh
# (the pins are read from that script). Needs the Android NDK, cmake >= 3.25, git, curl.
#   LIBRIME_SRC=<dir>    existing librime checkout with submodules (read only)
#   BOOST_TARBALL=<file> already downloaded boost source tarball
#   JOBS=<n>             compile jobs (default 8)
set -euo pipefail

android=$(cd "$(dirname "$0")/.." && pwd)
ios_script=$android/../iOS/Scripts/build-librime.sh
# Reuse upstream librime/octagram/boost/deps pins from iOS/Scripts/build-librime.sh.
pins=$(grep -E '^(LIBRIME_COMMIT|LIBRIME_OCTAGRAM_COMMIT|BOOST_VERSION|BOOST_SHA256|DEPS)=' "$ios_script")
eval "$pins"

ABI=arm64-v8a
API=26
JOBS=${JOBS:-8}
sdk=${ANDROID_HOME:-$HOME/Library/Android/sdk}
ndk=$sdk/ndk/28.2.13676358
[[ -f $ndk/build/cmake/android.toolchain.cmake ]] || { echo "NDK not found at $ndk" >&2; exit 1; }
cmake=$(command -v cmake || echo "$sdk/cmake/3.31.5/bin/cmake")

vendor=$android/vendor/librime
work=$vendor/build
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

dir=$work/$ABI
prefix=$dir/prefix
flags="-ffile-prefix-map=$src=librime -ffile-prefix-map=$work=build -I$prefix/include"
rm -rf "$dir"
mkdir -p "$prefix/include/opencc" "$prefix/lib"

configure() { # <source> <build> [args...]
  local s=$1 b=$2
  shift 2
  "$cmake" -S "$s" -B "$b" \
    -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI=$ABI -DANDROID_PLATFORM=android-$API -DANDROID_STL=c++_static \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_FLAGS="$flags" -DCMAKE_CXX_FLAGS="$flags" \
    -DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_PREFIX_PATH="$prefix" \
    -DCMAKE_FIND_ROOT_PATH="$prefix" -DCMAKE_INSTALL_LIBDIR=lib \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF "$@"
}
compile() { "$cmake" --build "$1" --parallel "$JOBS" "${@:2}"; }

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

rm -rf "$vendor/include" "$vendor/lib"
mkdir -p "$vendor/include" "$vendor/lib/$ABI"
cp "$src/src/rime_api.h" "$vendor/include/"
cp "$dir/rime/lib/librime.a" "$prefix"/lib/lib{leveldb,marisa,opencc,yaml-cpp}.a "$vendor/lib/$ABI/"
echo "Built $vendor"
