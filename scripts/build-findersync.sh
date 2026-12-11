#!/bin/bash
# Builds the OpenMount FinderSync extension (the "Refresh with
# OpenMount" Finder context menu) without Xcode: cross-compiles both
# architectures and lipo-merges them into one universal binary (the
# app itself ships universal since v0.5.0), assembles the .appex
# bundle, and ad-hoc signs with the sandbox entitlement (FinderSync
# extensions require App Sandbox ON; the main app stays unsandboxed).
#
# The extension communicates with the main app via
# DistributedNotificationCenter: no XPC, no App Groups, no shared files.
# The main app embeds the .appex inside its PlugIns directory.
#
# Minimum system version 13.0 matches the main app
# (LSMinimumSystemVersion in Packaging/Info.plist). The -Xlinker
# -bundle -Xlinker -dylib flags produce an MH_BUNDLE-style extension
# loadable by the FinderSync host and avoid the CLT SDK's SwiftUICore
# implicit-linking issue with -parse-as-library.
set -euo pipefail
cd "$(dirname "$0")/.."

SDK="$(xcrun --show-sdk-path)"
OUT="build/findersync"
APP="$OUT/OpenMountFinderSync.appex"
EXT_ID="$(python3 scripts/brand.py value bundleIdentifier)"
MIN_TARGET=13.0

rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS"

echo "==> Compiling the FinderSync extension (arm64 + x86_64)"
for ARCH in arm64 x86_64; do
    swiftc \
        -swift-version 5 \
        -target "${ARCH}-apple-macos${MIN_TARGET}" \
        -sdk "$SDK" \
        -framework FinderSync \
        -framework Foundation \
        -Xlinker -bundle \
        -Xlinker -dylib \
        -emit-executable \
        -o "$OUT/OpenMountFinderSync.${ARCH}" \
        Sources/OpenMountFinderSync/FinderSyncExtension.swift
done

echo "==> Lipo-merging into one universal binary"
lipo -create \
    -output "$APP/Contents/MacOS/OpenMountFinderSync" \
    "$OUT/OpenMountFinderSync.arm64" \
    "$OUT/OpenMountFinderSync.x86_64"
rm -f "$OUT/OpenMountFinderSync.arm64" "$OUT/OpenMountFinderSync.x86_64"

echo "==> Assembling the .appex bundle"
cp Packaging/findersync/Info.plist "$APP/Contents/Info.plist"
PLIST="$APP/Contents/Info.plist"
python3 -c "import re; t=open('$PLIST').read(); t=re.sub(r'\\\$\\(PRODUCT_BUNDLE_IDENTIFIER\\)', '$EXT_ID', t); open('$PLIST','w').write(t)"

echo "==> Ad-hoc signing with the sandbox entitlement"
codesign --force --sign - \
    --entitlements Packaging/findersync/entitlements.plist \
    "$APP"

echo "==> Verifying the universal binary"
lipo -info "$APP/Contents/MacOS/OpenMountFinderSync"
codesign --verify --strict "$APP"

echo "==> Built $APP (universal)"
