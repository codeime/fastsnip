#!/bin/bash
# Build Fastsnip.app for macOS (Apple Silicon and Intel). Needs only the Xcode Command Line Tools:
#   xcode-select --install
# Output: macos/build/Fastsnip.app. With --zip also Fastsnip_<version>_mac.zip, and
# sniplite_<version>_macos.zip: what sniplite (the name before) updates itself to, a sniplite.app
# that puts the Fastsnip.app inside it in its own place (Sources/SnipLite/Rename.swift).
# SIGN_ID="Developer ID Application: ..." ./build.sh signs with your certificate instead of ad hoc.
set -euo pipefail
cd "$(dirname "$0")"
# the release workflow passes the tag's version; a local build takes the latest release tag
VERSION=${VERSION:-$(git describe --tags --match 'macos-v*' --abbrev=0 2>/dev/null | sed 's/^macos-v//')}
VERSION=${VERSION:-1.0.0}
# CFBundleVersion takes numbers only: the version without its pre-release part, then the build
# number when there is one (the release workflow's run number), so 1.1.0-beta.1, beta.2 and 1.1.0
# each get a higher one (1.1.0.41, 1.1.0.42, 1.1.0.45)
BUNDLE_VERSION=${VERSION%%-*}${BUILD_NUMBER:+.$BUILD_NUMBER}
APP=build/Fastsnip.app
ARCHS=${ARCHS:-"arm64 x86_64"}

bins=()
for a in $ARCHS; do
  # the native build system: the newer one fails on some Command Line Tools installs
  swift build -c release --arch "$a" -Xswiftc -O --build-system native 2>/dev/null \
    || swift build -c release --arch "$a" -Xswiftc -O
  bins+=(".build/$a-apple-macosx/release/SnipLite")
done

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "${bins[@]}" -output "$APP/Contents/MacOS/Fastsnip"
strip -x "$APP/Contents/MacOS/Fastsnip"

# icon: Resources/AppIcon.icns, made from the 1024 master by make-icon.sh (every size macOS wants,
# PNGs compressed losslessly: about half of what sips and iconutil give). The artwork fills
# the standard icon shape, so macOS draws it with no plate or light edge around it. Without that
# file it is made here, larger, with sips and iconutil.
if [ -f Resources/AppIcon.icns ]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/Fastsnip.icns"
else
  ICONSET=build/Fastsnip.iconset
  rm -rf "$ICONSET"; mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Fastsnip.icns"
  rm -rf "$ICONSET"
fi

plist() {   # <name> <app id>
cat <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$1</string>
  <key>CFBundleDisplayName</key><string>$1</string>
  <key>CFBundleIdentifier</key><string>$2</string>
  <key>CFBundleExecutable</key><string>$1</string>
  <key>CFBundleIconFile</key><string>$1</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUNDLE_VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <!-- malloc returns the screen images of a capture to the system at once instead of caching
       them: about 15 MB between captures instead of 70, and a lower peak while capturing -->
  <key>LSEnvironment</key><dict><key>MallocLargeCache</key><string>0</string></dict>
  <key>NSAutoFillRequiresTextContentTypeForOneTimeCodeOnMac</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string><string>zh-Hant</string></array>
</dict>
</plist>
PLIST
}
plist Fastsnip io.github.codeime.fastsnip > "$APP/Contents/Info.plist"

# a fixed identity keeps macOS permissions across rebuilds: SIGN_ID, else the local certificate
# from ./make-cert.sh, else ad hoc (permissions must then be granted again after each build)
if [ -z "${SIGN_ID:-}" ] && security find-identity -v -p codesigning 2>/dev/null | grep -q "sniplite Local Signing"; then
  SIGN_ID="sniplite Local Signing"
fi
codesign --force --deep --options runtime --sign "${SIGN_ID:--}" "$APP"
echo "signed with: ${SIGN_ID:-ad hoc}"
echo "built $APP ($(du -sh "$APP" | cut -f1), $(lipo -archs "$APP/Contents/MacOS/Fastsnip"))"

if [ "${1:-}" = "--zip" ]; then
  pack() { (cd "$(dirname "$1")" && rm -f "$2" && ditto -c -k --keepParent "$(basename "$1")" "$2"); echo "packed $2 ($(du -h "$2" | cut -f1))"; }

  # Universal zip (for manual download and older updaters)
  pack "$APP" "$(pwd)/build/Fastsnip_${VERSION}_mac.zip"

  # Per-architecture zips (arm64 / x86_64) for native single-arch self-updates
  for a in $ARCHS; do
    ARCH_DIR="build/arch-$a"
    ARCH_APP="$ARCH_DIR/Fastsnip.app"
    rm -rf "$ARCH_DIR"
    mkdir -p "$ARCH_DIR"
    ditto "$APP" "$ARCH_APP"
    cp ".build/$a-apple-macosx/release/SnipLite" "$ARCH_APP/Contents/MacOS/Fastsnip"
    strip -x "$ARCH_APP/Contents/MacOS/Fastsnip"
    codesign --force --deep --options runtime --sign "${SIGN_ID:--}" "$ARCH_APP"
    pack "$ARCH_APP" "$(pwd)/build/Fastsnip_${VERSION}_mac_${a}.zip"
    rm -rf "$ARCH_DIR"
  done

  # for sniplite's updater, which takes only this name and app id
  OLD=build/sniplite.app
  rm -rf "$OLD"
  mkdir -p "$OLD/Contents/MacOS" "$OLD/Contents/Resources"
  cp "$APP/Contents/MacOS/Fastsnip" "$OLD/Contents/MacOS/sniplite"
  cp "$APP/Contents/Resources/Fastsnip.icns" "$OLD/Contents/Resources/sniplite.icns"
  ditto "$APP" "$OLD/Contents/Resources/Fastsnip.app"
  plist sniplite io.github.codeime.sniplite > "$OLD/Contents/Info.plist"
  codesign --force --options runtime --sign "${SIGN_ID:--}" "$OLD"
  codesign --verify --deep --strict "$OLD"
  pack "$OLD" "$(pwd)/build/sniplite_${VERSION}_macos.zip"
  rm -rf "$OLD"
fi
