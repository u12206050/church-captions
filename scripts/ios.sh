#!/bin/bash
# Prepares the iPhone and iPad app: builds the core and makes phone/ios/ChurchCaptions.xcodeproj.
# Then open that project, pick your team under "Signing & Capabilities", and press Run.
# Needs a Mac with Xcode 26 or later, Blood 0.0.28 and xcodegen (brew install xcodegen).
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
data="$HOME/Library/Application Support/ChurchCaptions/phone"
version=0.6.0
build=phone/ios/build
mkdir -p "$build"

# ---- the speech engine ----
if [ ! -d "$data/ios/TranscribeCpp.xcframework" ]; then
    mkdir -p "$data/dl" "$data/ios"
    curl -fL --retry 3 --progress-bar -o "$data/dl/xcf.zip" "https://github.com/handy-computer/transcribe.cpp/releases/download/v$version/TranscribeCpp.xcframework.zip"
    unzip -q "$data/dl/xcf.zip" -d "$data/ios"
fi
rm -rf "$build/TranscribeCpp.xcframework"
# Only the iPhone and simulator parts.
xcf="$data/ios/TranscribeCpp.xcframework"
xcodebuild -create-xcframework -framework "$xcf/ios-arm64/CTranscribe.framework" \
    -framework "$xcf/ios-arm64_x86_64-simulator/CTranscribe.framework" -output "$build/TranscribeCpp.xcframework" >/dev/null
cp "$xcf"/LICENSE* "$build/"

# ---- the core, from Blood ----
blood build captions.phone.run --emit staticlib --target ios-arm64 -o "$build/libcaptions-ios.a" &
blood build captions.phone.run --emit staticlib --target ios-sim-arm64 -o "$build/libcaptions-sim.a" &
wait %1; wait %2

(cd phone/ios && xcodegen --quiet)
echo "Now open phone/ios/ChurchCaptions.xcodeproj"
