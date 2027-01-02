#!/bin/sh
# Rebuilds android/app/src/main/jniLibs/arm64-v8a/libtinyasr.so from the pinned
# TinyASR source and checks that the result is identical to the bundled file.
#
# Needs: git, Rust 1.101.0 with the aarch64-linux-android target, Android NDK r28c.
#   rustup toolchain install 1.101.0 --profile minimal --target aarch64-linux-android
# Usage: build_android.sh [empty work directory]
set -eu
COMMIT=1aeee83863b9fd795a8b994965d379735dfdab67
RUST=1.101.0
NDK_VERSION=28.2.13676358

here=$(cd "$(dirname "$0")" && pwd)
bundled="$here/../../android/app/src/main/jniLibs/arm64-v8a/libtinyasr.so"
work=${1:-$(mktemp -d)}
sdk=${ANDROID_HOME:-$HOME/Library/Android/sdk}
clang=$(echo "$sdk/ndk/$NDK_VERSION/toolchains/llvm/prebuilt"/*/bin/clang)
[ -x "$clang" ] || { echo "Android NDK $NDK_VERSION not found in $sdk" >&2; exit 1; }

# Only the library source: the repository also holds large model files.
git clone --quiet --filter=blob:none --no-checkout https://github.com/dkaraush/tinyasr "$work/source"
git -C "$work/source" sparse-checkout set --no-cone '/src/' '/include/' '/Cargo.toml' '/README.md' '/LICENSE'
git -C "$work/source" -c advice.detachedHead=false checkout --quiet "$COMMIT"

(cd "$work/source" && RUSTUP_TOOLCHAIN=$RUST cargo build --release \
  --features c-api --target aarch64-linux-android --target-dir "$work/target")

# API 24 is Ovolo's lowest version. 16 KB alignment is needed by newer devices.
"$clang" --target=aarch64-linux-android24 -shared -o "$work/libtinyasr.so" \
  -Wl,--whole-archive "$work/target/aarch64-linux-android/release/libtinyasr.a" -Wl,--no-whole-archive \
  -Wl,--gc-sections -Wl,--no-undefined -Wl,--strip-all \
  -Wl,--version-script="$here/exports.map" -Wl,-z,max-page-size=16384 \
  -Wl,-soname,libtinyasr.so -ldl -lm

if cmp "$work/libtinyasr.so" "$bundled"; then
  echo "Identical to the bundled library."
else
  echo "Different from the bundled library: $work/libtinyasr.so" >&2
  exit 1
fi
