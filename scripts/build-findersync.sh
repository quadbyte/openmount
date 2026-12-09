#!/bin/bash
# Builds the OpenMount FinderSync extension (the "Refresh with
# OpenMount" Finder context menu) without Xcode: compiles the extension
# binary with swiftc, assembles the .appex bundle, and ad-hoc signs
# with the sandbox entitlement (FinderSync extensions require it).
#
# The extension communicates with the main app via
# DistributedNotificationCenter: no XPC, no App Groups, no shared files.
# The main app embeds the .appex inside its PlugIns directory.
set -euo pipefail
cd "$(dirname "$0")/.."

SDK="$(xcrun --show-sdk-path)"
OUT="build/findersync"
EXT_ID="$(python3 scripts/brand.py value bundleIdentifier)"

rm -rf "$OUT"
mkdir -p "$OUT/OpenMountFinderSync.appex/Contents/MacOS"

echo "==> Compiling the FinderSync extension"
swiftc \
    -swift-version 5 \
    -target arm64-apple-macos26.0 \
    -sdk "$SDK" \
    -framework FinderSync \
    -framework Foundation \
    -Xlinker -bundle \
    -Xlinker -dylib \
    -emit-executable \
    -o "$OUT/OpenMountFinderSync.appex/Contents/MacOS/OpenMountFinderSync" \
    Sources/OpenMountFinderSync/FinderSyncExtension.swift

echo "==> Assembling the .appex bundle"
cp Packaging/findersync/Info.plist "$OUT/OpenMountFinderSync.appex/Contents/Info.plist"
PLIST="$OUT/OpenMountFinderSync.appex/Contents/Info.plist"
python3 -c "import re; t=open('$PLIST').read(); t=re.sub(r'\\\$\\(PRODUCT_BUNDLE_IDENTIFIER\\)', '$EXT_ID', t); open('$PLIST','w').write(t)"


echo "==> Ad-hoc signing with the sandbox entitlement"
codesign --force --sign - \
    --entitlements Packaging/findersync/entitlements.plist \
    "$OUT/OpenMountFinderSync.appex"

echo "==> Built $OUT/OpenMountFinderSync.appex"
echo "==> Embed into the app bundle: cp -R $OUT/OpenMountFinderSync.appex OpenMount.app/Contents/PlugIns/"
