#!/usr/bin/env bash
# Static recon on an extracted Muzz .app bundle.
# usage: ./recon.sh /path/to/Payload/Muzz.app
set -uo pipefail

APP="${1:-Payload/Muzz.app}"
BIN="$APP/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Info.plist" 2>/dev/null || basename "$APP" .app)"

[ -f "$BIN" ] || { echo "no binary at $BIN"; exit 1; }

echo "== binary =="
file "$BIN"
ls -lh "$BIN"

echo
echo "== frameworks / dylibs =="
ls "$APP/Frameworks" 2>/dev/null | head -40
echo "--- linked ---"
strings -a "$BIN" | grep -oE '/System/Library/Frameworks/[A-Za-z]+\.framework' | sort -u

echo
echo "== react native / hermes =="
for f in main.jsbundle index.bundle index.android.bundle; do
  [ -f "$APP/$f" ] && ls -lh "$APP/$f"
done
strings -a "$BIN" | grep -cE 'RCTBridge|RCTBatchedBridge|hermes' | sed 's/^/rn-hits: /'

echo
echo "== likely limit / entitlement symbols =="
strings -a "$BIN" | grep -iE \
  'remaining|quota|limit|entitle|purchas|paywall|subscri|premium|gold|platinum|boost|compliment|credit|consume|restore' \
  | grep -vE '^_' | sort -u | head -200

echo
echo "== objc class names (muzz-ish prefixes) =="
strings -a "$BIN" | grep -E '^_?T\$' | sed 's/^_*T\$//' | sort -u | head -300

echo
echo "== swift demangled-ish =="
strings -a "$BIN" | grep -E '^\$s[0-9]+' | head -50

echo
echo "== Info.plist of interest =="
/usr/libexec/PlistBuddy -c 'Print' "$APP/Info.plist" 2>/dev/null | grep -iE 'version|bundle|ATS|NSAppTransport' | head -20
