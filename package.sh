#!/bin/sh
# Make a zip to hand to a colleague: the source, the build script, the docs and a prebuilt binary
# (this Mac's architecture, ad-hoc signed). Run ./build.sh first, or this does it.
set -e
cd "$(dirname "$0")"
VERSION=$(sed -n 's/^let version = "\(.*\)"/\1/p' floatview.swift)
./build.sh >/dev/null
if ! ./floatview --selftest > /tmp/floatview-selftest.$$ 2>&1; then
  cat /tmp/floatview-selftest.$$; rm -f /tmp/floatview-selftest.$$
  echo "selftest failed; not packaging"; exit 1
fi
rm -f /tmp/floatview-selftest.$$
codesign --force --sign - floatview 2>/dev/null || true
OUT="floatview-$VERSION"
rm -rf "dist/$OUT" && mkdir -p "dist/$OUT/docs"
cp floatview floatview.swift build.sh README.md GUIDE.md "dist/$OUT/"
cp docs/*.png "dist/$OUT/docs/"
( cd dist && rm -f "$OUT.zip" && zip -qr "$OUT.zip" "$OUT" )
echo "wrote dist/$OUT.zip  ($(du -h "dist/$OUT.zip" | cut -f1)), arch $(uname -m)"
