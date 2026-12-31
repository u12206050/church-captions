#!/bin/bash
# Builds "dist/Church Captions.apk" for 64-bit Android phones (Android 9 or later).
# Needs a Mac with Blood 0.0.28, Java 17, the Android SDK (platform 36, build-tools 36.0.0), its
# NDK r28 or later, and uv, which fetches cmake and ninja. `--test` makes a build that can play a
# sound file in place of the microphone: adb shell am start -n org.churchcaptions/.MainActivity
# --es play /data/local/tmp/talk.wav
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
tools="$sdk/build-tools/36.0.0"
platform="$sdk/platforms/android-36/android.jar"
export ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-$(ls -d "$sdk"/ndk/* 2>/dev/null | sort -V | tail -1)}"
export JAVA_HOME="${JAVA_HOME:-$(/usr/libexec/java_home -v 17)}"
java="$JAVA_HOME/bin"
[ -d "$ANDROID_NDK_HOME" ] || { echo "Install the Android NDK first (Android Studio, SDK Manager, SDK Tools)." >&2; exit 1; }
strip="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/darwin-x86_64/bin/llvm-strip"
data="$HOME/Library/Application Support/ChurchCaptions/phone"

# ---- the speech engine, built once ----
version=0.6.0
lib="$data/engine-android-$version"
if [ ! -f "$lib/libtranscribe.so" ]; then
    mkdir -p "$data/dl" "$data/engine-src"
    if [ ! -f "$data/engine-src/CMakeLists.txt" ]; then
        curl -fL --retry 3 --progress-bar -o "$data/dl/transcribe.tar.gz" "https://github.com/handy-computer/transcribe.cpp/archive/refs/tags/v$version.tar.gz"
        tar -xzf "$data/dl/transcribe.tar.gz" -C "$data/engine-src" --strip-components 1
    fi
    build=$(mktemp -d)
    # One processor module for each generation of phone; the engine picks the best at run time.
    uvx --from cmake --with ninja cmake -S "$data/engine-src" -B "$build" -G Ninja \
        -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake" -DANDROID_ABI=arm64-v8a \
        -DANDROID_PLATFORM=android-28 -DANDROID_STL=c++_static -DCMAKE_BUILD_TYPE=Release \
        -DTRANSCRIBE_BUILD_TESTS=OFF -DTRANSCRIBE_BUILD_EXAMPLES=OFF -DTRANSCRIBE_BUILD_SHARED=ON \
        -DTRANSCRIBE_GGML_BACKEND_DL=ON -DGGML_CPU_ALL_VARIANTS=ON -DTRANSCRIBE_METAL=OFF >/dev/null
    uvx --from cmake --with ninja cmake --build "$build"
    mkdir -p "$lib.part"
    find "$build" -name "*.so" -exec cp {} "$lib.part/" \;
    "$strip" --strip-unneeded "$lib.part"/*.so
    mv "$lib.part" "$lib"
    rm -rf "$build"
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/apk/lib/arm64-v8a" "$work/apk/assets/bibles" "$work/classes" "$work/dex" "$work/gen"

# ---- the core, from Blood ----
blood build captions.phone.run --emit cdylib --target android-arm64 -o "$work/apk/lib/arm64-v8a/libcaptions.so"
"$strip" --strip-unneeded "$work/apk/lib/arm64-v8a/libcaptions.so"
cp "$lib"/*.so "$work/apk/lib/arm64-v8a/"
cp assets/bibles/*.txt "$work/apk/assets/bibles/"
cp LICENCES.md "$work/apk/assets/"
cp "$data/engine-src/LICENSE" "$work/apk/assets/LICENCE-engine.txt"
cat "$data/engine-src/THIRD-PARTY-LICENSES.md" >> "$work/apk/assets/LICENCE-engine.txt"

# ---- the screen, from Java ----
debug=(); [ "${1:-}" = "--test" ] && debug=(--debug-mode)
"$tools/aapt2" compile --dir phone/android/res -o "$work/res.zip"
"$tools/aapt2" link -o "$work/base.apk" -I "$platform" --manifest phone/android/AndroidManifest.xml --java "$work/gen" \
    --min-sdk-version 28 --target-sdk-version 36 ${debug[@]+"${debug[@]}"} "$work/res.zip"
"$java/javac" -nowarn -source 17 -target 17 -Xlint:-options -classpath "$platform" -d "$work/classes" $(find phone/android/src "$work/gen" -name "*.java")
"$java/java" -cp "$tools/lib/d8.jar" com.android.tools.r8.D8 --release --min-api 28 --lib "$platform" --output "$work/dex" $(find "$work/classes" -name "*.class")
cp "$work/dex/classes.dex" "$work/apk/"
(cd "$work/apk" && zip -q -r "$work/base.apk" classes.dex lib assets)
"$tools/zipalign" -f -P 16 4 "$work/base.apk" "$work/aligned.apk"
# Signed with this Mac's Android test key, so a newer build installs over an older one.
key="$HOME/.android/debug.keystore"
[ -f "$key" ] || { mkdir -p "$HOME/.android"; "$java/keytool" -genkeypair -keystore "$key" -storepass android -keypass android -alias androiddebugkey -keyalg RSA -validity 10000 -dname "CN=Android Debug,O=Android,C=US"; }
mkdir -p dist
out="dist/Church Captions.apk"; [ "${1:-}" = "--test" ] && out="${2:?where to put the test build}"
"$java/java" -jar "$tools/lib/apksigner.jar" sign --ks "$key" --ks-pass pass:android --out "$work/signed.apk" "$work/aligned.apk"
mv "$work/signed.apk" "$out"
echo "Built $out ($(du -h "$out" | cut -f1 | tr -d ' '))"
