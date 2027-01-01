#!/bin/bash
# Builds "dist/Church Captions.app". Needs an Apple silicon Mac with macOS 15 or later, Xcode's
# command line tools, and Blood 0.0.28 (https://blood-lang.org).
# Say which speech to download: scripts/mac.sh [english|norwegian|both]. English is the default.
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
cp assets/viewer.html assets/subtitles.html "$app/Resources/"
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
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Church Captions listens to the microphone to write down what is said. The sound never leaves this computer.</string>
<key>NSAudioCaptureUsageDescription</key><string>Church Captions listens to the sound playing on this computer to write down what is said. The sound never leaves this computer.</string>
</dict></plist>
P
# Signed for this Mac only. Sharing it with others needs an Apple Developer signature.
codesign --force --sign - "$app"/Frameworks/engine/*.dylib "$app/Frameworks/libcctranslate.dylib"
codesign --force --sign - "$work/Church Captions.app"
codesign --verify --deep --strict "$work/Church Captions.app"
mkdir -p dist
rm -rf "dist/Church Captions.app"
mv "$work/Church Captions.app" dist/
echo "Built dist/Church Captions.app"
