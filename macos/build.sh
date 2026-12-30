#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")/.."
work=build/macos
mkdir -p "$work" release
stage=$(mktemp -d "$work/package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="CodexQuotaFloat.app"
bundle="$stage/$app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources" "$work/Quota.iconset"
export CLANG_MODULE_CACHE_PATH="$PWD/build/cache"
for arch in arm64 x86_64; do
    xcrun swiftc -O -target "$arch-apple-macos13.0" macos/{Quota,Widget,App,main}.swift -o "$work/$arch"
done
exe="$bundle/MacOS/CodexQuotaFloat"
xcrun lipo -create "$work/arm64" "$work/x86_64" -output "$exe"
for arch in arm64 x86_64; do xcrun lipo "$exe" -verify_arch "$arch"; done
version=$(sed -n 's/^let version = "\(.*\)"$/\1/p' macos/Quota.swift)
grep -Fqx "APP_VERSION = \"$version\"" release_source.py
xcrun swift macos/icon.swift "$work/Quota.iconset"
iconutil -c icns "$work/Quota.iconset" -o "$bundle/Resources/Quota.icns"
cp LICENSE "$bundle/Resources/"
cat > "$bundle/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>io.github.shuyuyan.codex-quota-float</string>
  <key>CFBundleName</key><string>Codex Quota Float</string>
  <key>CFBundleExecutable</key><string>CodexQuotaFloat</string>
  <key>CFBundleIconFile</key><string>Quota.icns</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
plutil -lint "$bundle/Info.plist"
codesign --force --sign - --timestamp=none "$stage/$app"
codesign --verify --strict --all-architectures "$stage/$app"
cp README.md THIRD_PARTY_NOTICES.md LICENSE "$stage/"
archive="CodexQuotaFloat-$version-macos-universal.zip"
(cd "$stage" && /usr/bin/zip -q -X -r "../$archive" "$app" LICENSE README.md THIRD_PARTY_NOTICES.md)
mv "$work/$archive" "release/$archive"
(cd release && shasum -a 256 "$archive" > "$archive.sha256")
if [[ -d "$work/$app" ]]; then
    mv "$work/$app" "$stage/previous.app"
fi
mv "$stage/$app" "$work/"
echo "$work/$app  release/$archive"
