#!/bin/bash
# Puts the online relay for "Share with phones" on your Cloudflare account, or updates it. Needs
# Node.js 22 or later. Run it once, on the Mac that has the app:
#   scripts/relay.sh             the room for each link stays in the EU
#   scripts/relay.sh --anywhere  the same without that promise, if your account cannot do it
# It makes the secret key itself and never shows it. Run it again to update the relay; the key and the
# links stay the same.
set -euo pipefail
cd "$(dirname "$0")/../relay"
command -v npx >/dev/null || { echo "Install Node.js first: https://nodejs.org" >&2; exit 1; }
where=yes
[ "${1:-}" = --anywhere ] && where=no
data="$HOME/Library/Application Support/ChurchCaptions"
code="$data/relay.txt"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
umask 077
export WRANGLER_SEND_METRICS=false
wrangler() { npx --yes wrangler@4 "$@"; }

if ! wrangler whoami 2>/dev/null | grep -qi "logged in"; then wrangler login; fi
# Without the key in place the relay lets nobody write, so this order is safe.
WRANGLER_OUTPUT_FILE_PATH="$work/out.json" wrangler deploy --var "EU_ONLY:$where"
site=$(grep -oE 'https://[A-Za-z0-9.-]+' "$work/out.json" | head -1)
[ -n "$site" ] || { echo "The relay is up, but its address was not found." >&2; exit 1; }

key=""
[ -f "$code" ] && key=$(cut -d'#' -f2 -s "$code" | tr -d '\n')
[ -n "$key" ] || key=$(openssl rand -hex 24)
printf '%s' "$key" | wrangler secret put PUBLISH_KEY

# A reader's connection to an empty room, as a phone makes it.
status=000
for _ in 1 2 3 4 5 6 7 8 9 10; do
    status=$(curl -s -o /dev/null -m 5 -w '%{http_code}' --http1.1 -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
        -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' "$site/aaaaaaaaaa/live" || true)
    [ "$status" = 101 ] && break
    sleep 3
done
if [ "$status" != 101 ]; then
    echo "The relay is there but does not work yet (answer $status)." >&2
    [ $where = yes ] && echo "If this goes on, your account may not keep rooms in the EU. scripts/relay.sh --anywhere leaves that out." >&2
    exit 1
fi

mkdir -p "$data"
printf '%s#%s\n' "$site" "$key" > "$code.part"
mv "$code.part" "$code"
echo
echo "The relay works: $site"
echo "Close Church Captions and open it again, then press Share."
echo "For another computer, copy this file to the same place there. Treat it as a password:"
echo "  $code"
