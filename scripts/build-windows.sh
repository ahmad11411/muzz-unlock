#!/usr/bin/env bash
# Build MuzzUnlock.dylib on Windows — no Mac, no Xcode, no Theos, no SDK.
#
# Needs only clang + ld64.lld from the portable LLVM bundle in toolchain/.
# The tweak is headerless pure C and links with -undefined dynamic_lookup, so
# there is nothing to link against: every ObjC symbol resolves at runtime.
set -euo pipefail

cd "$(dirname "$0")/.."

LLVM_DIR="${LLVM_DIR:-}"
if [ -z "$LLVM_DIR" ]; then
  for cand in "$PWD/toolchain/llvm" "$PWD"/toolchain/clang+llvm-*; do
    if [ -x "$cand/bin/clang.exe" ]; then LLVM_DIR="$cand"; break; fi
  done
fi
CLANG="$LLVM_DIR/bin/clang.exe"
LLD="$LLVM_DIR/bin/ld64.lld.exe"

[ -x "$CLANG" ] || { echo "clang not found at $CLANG"; exit 1; }
[ -x "$LLD" ]   || { echo "ld64.lld not found at $LLD"; exit 1; }

mkdir -p build out

echo "== compile =="
"$CLANG" \
  -target arm64-apple-ios15.0 \
  -O2 -fno-stack-protector -fno-omit-frame-pointer \
  -Wall -Wextra -Wno-unused-parameter \
  -c tweak/MuzzUnlock.c \
  -o build/MuzzUnlock.o

echo "== link =="
"$LLD" \
  -arch arm64 \
  -platform_version ios 15.0 15.0 \
  -dylib \
  -install_name @rpath/MuzzUnlock.dylib \
  -undefined dynamic_lookup \
  -o out/MuzzUnlock.dylib \
  build/MuzzUnlock.o

echo "== result =="
ls -lh out/MuzzUnlock.dylib
file out/MuzzUnlock.dylib 2>/dev/null || true

echo
echo "copy out/MuzzUnlock.dylib into LiveContainer's Muzz tweak folder."
