#!/bin/bash
# Downloads the speech models and the Mac speech engine, checking each file.
#   scripts/fetch.sh              for English speech (about 640 MB)
#   scripts/fetch.sh norwegian    for Norwegian speech (about 600 MB)
#   scripts/fetch.sh both         for both (about 1.1 GB)
# Files already here and intact are left alone.
set -euo pipefail
want="${1:-english}"
case "$want" in english|norwegian|both) ;; *) echo "Say english, norwegian or both." >&2; exit 1;; esac
data="$HOME/Library/Application Support/ChurchCaptions"
mkdir -p "$data/models" "$data/bibles"

get() { # url file sha256
    if [ -f "$2" ] && [ "$(shasum -a 256 "$2" | cut -d' ' -f1)" = "$3" ]; then echo "ok        $(basename "$2")"; return; fi
    echo "fetching  $(basename "$2")"
    curl -fL --retry 3 --progress-bar -o "$2.part" "$1"
    if [ "$(shasum -a 256 "$2.part" | cut -d' ' -f1)" != "$3" ]; then rm -f "$2.part"; echo "The download of $(basename "$2") was damaged. Please run this again." >&2; exit 1; fi
    mv "$2.part" "$2"
}
hub=https://huggingface.co/handy-computer
[ "$want" = norwegian ] || get $hub/cohere-transcribe-2.0-nano-gguf/resolve/e964315c3683c5c767418452ccce0819f455ac11/cohere-transcribe-2.0-nano-Q8_0.gguf \
    "$data/models/cohere-transcribe-2.0-nano-Q8_0.gguf" 2afb16bce03e75f2c25aefc3dbc0eaba8734a98a6ddb3bba50147d6b6fcbcd89
[ "$want" = english ] || get https://huggingface.co/KlangAI/pianissimo-no-gguf/resolve/5ed9d63ae367a4e9d8e0136452d63882c1bbecf8/pianissimo-no-Q4_K_M.gguf \
    "$data/models/pianissimo-no-Q4_K_M.gguf" 108cfbfc3f4b5b716f965f0e396e0ab9e9d9bc93b23f5c1f2a4f4cf90c933fb4
get $hub/Nemotron-3-Diarization-gguf/resolve/dfb4385f5adcd8a108821404b787dbf3835b4590/Nemotron-3-Diarization-Q8_0.gguf \
    "$data/models/Nemotron-3-Diarization-Q8_0.gguf" 8bb6dbb3de10c94f2b413e83e0219f6a7c4a86e3a9be3074e2b46e17b9770028
get $hub/silero-vad-v6.2-gguf/resolve/a9b2d61c20ae4ddf3644edb34969e8185a485448/silero-vad-v6.2-F32.gguf \
    "$data/models/silero-vad-v6.2-F32.gguf" 0d871a800c420fdd5d1b17a3aea4296d1c39608f0ff4a9295eb76457eb1c88e6
get https://github.com/handy-computer/transcribe.cpp/releases/download/v0.6.0/transcribe-native-0.6.0-macos-arm64-metal.tar.gz \
    "$data/engine-macos.tar.gz" fd0449374270bf29e38669dbb503d9ab646b0ee6f04a6fff208f2e76c41bde2a
# Cloudflare's own build of cloudflared, for links that work everywhere. It goes inside the app. Take a newer
# one at least once a year: Cloudflare stops helping older ones.
get https://github.com/cloudflare/cloudflared/releases/download/2026.12.2/cloudflared-darwin-arm64.tgz \
    "$data/cloudflared-macos.tar.gz" 9a01239dc2fbdb1af4b7ea7230db612069ae2e6a2ca4466ee70e18b04b7156e3
mkdir -p "$data/engine"
tar -xzf "$data/engine-macos.tar.gz" -C "$data/engine" --strip-components 1
