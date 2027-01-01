#!/bin/bash
# Builds "dist/Church Captions.app". Needs an Apple silicon Mac with macOS 15 or later, Xcode's
# command line tools, and Blood 0.0.28 (https://blood-lang.org).
# Say which speech to download: scripts/mac.sh [english|norwegian|both]. English is the default.
# To make an app for other people's Macs, name the Apple certificate in your keychain to sign it with:
#   SIGN_AS="Developer ID Application" scripts/mac.sh both
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
command -v blood >/dev/null || { echo "Install Blood 0.0.28 first: https://blood-lang.org" >&2; exit 1; }
scripts/fetch.sh "${1:-english}"
data="$HOME/Library/Application Support/ChurchCaptions"
engine="$data/engine"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app="$work/Church Captions.app/Contents"
mkdir -p "$app/MacOS" "$app/Frameworks/engine" "$app/Helpers" "$app/Resources/bibles" "$app/Resources/models" "$app/Resources/licences"
blood build captions.main.main -o "$app/MacOS/ChurchCaptions"
# Translates with macOS itself, from macOS 26. On an older Mac the words are shown as they are said.
swiftc -O -emit-library -target arm64-apple-macos15.0 -module-name cctranslate native/translate_mac.swift -o "$app/Frameworks/libcctranslate.dylib"
cp "$engine"/*.dylib "$app/Frameworks/engine/"
tar -xzf "$data/cloudflared-macos.tar.gz" -C "$app/Helpers" cloudflared
# Every speech model on this Mac goes along, so the app can be copied to another Mac as it is. -c takes no extra room.
cp -c "$data"/models/*.gguf "$app/Resources/models/"
cp assets/bibles/*.txt "$app/Resources/bibles/"
cp assets/viewer.html assets/subtitles.html assets/icon.icns "$app/Resources/"
# The icon for macOS 26 and later, made from assets/AppIcon.icon with Xcode's actool.
cp assets/icon.car "$app/Resources/Assets.car"
cp LICENSE.md PAID-LICENCE.md LICENCES.md assets/cloudflared-licence.txt "$app/Resources/licences/"
[ -d "$engine/licenses" ] && cp -R "$engine/licenses" "$app/Resources/licences/engine"
cat > "$app/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Church Captions</string>
<key>CFBundleDisplayName</key><string>Church Captions</string>
<key>CFBundleIdentifier</key><string>local.church-captions</string>
<key>CFBundleExecutable</key><string>ChurchCaptions</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Church Captions listens to the microphone to write down what is said. The sound never leaves this computer.</string>
<key>NSAudioCaptureUsageDescription</key><string>Church Captions listens to the sound playing on this computer to write down what is said. The sound never leaves this computer.</string>
</dict></plist>
P
# Without SIGN_AS the app is signed for this Mac only. With it, the signature gets Apple's time stamp, so it outlives
# the certificate, and macOS guards the running app; the entitlement lets such an app hear the microphone.
# cloudflared keeps Cloudflare's own signature.
with=(--force --sign "${SIGN_AS:--}")
if [ -n "${SIGN_AS:-}" ]; then
    cat > "$work/entitlements.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.device.audio-input</key><true/></dict></plist>
P
    with+=(--timestamp --options runtime)
fi
codesign "${with[@]}" "$app"/Frameworks/engine/*.dylib "$app/Frameworks/libcctranslate.dylib"
codesign "${with[@]}" ${SIGN_AS:+--entitlements "$work/entitlements.plist"} "$work/Church Captions.app"
codesign --verify --deep --strict "$work/Church Captions.app"
mkdir -p dist
rm -rf "dist/Church Captions.app"
mv "$work/Church Captions.app" dist/
echo "Built dist/Church Captions.app"
