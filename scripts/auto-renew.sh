#!/usr/bin/env bash
# Keep the free-team install on the phone from expiring. Runs daily (cron
# kickstarts the com.strongbabe.auto-renew launch agent) and only reinstalls
# when the installed build has under 2 days left, so a day when the phone or
# Mac is away just retries the next day.
#
# Builds origin/main in its own worktree (build/renew), never the working
# tree, so half-finished or unreviewed changes don't land on the phone.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
WT="$REPO/build/renew"
APP_REL="build/DeviceData/Build/Products/Debug-iphoneos/StrongBabeClub.app"

echo "== $(date)"
notify() { osascript -e "display notification \"$1\" with title \"Strong Babe\"" || true; }
expiry_secs() {
  local exp
  exp="$(security cms -D -i "$1/embedded.mobileprovision" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null)" || return 1
  date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$exp" +%s
}

# The most recent phone build, manual or automatic, is what's on the phone.
latest=""
for app in "$REPO/$APP_REL" "$WT/$APP_REL"; do
  [[ -d "$app" ]] || continue
  if [[ -z "$latest" || "$app" -nt "$latest" ]]; then latest="$app"; fi
done
if [[ -n "$latest" ]] && exp="$(expiry_secs "$latest")" && (( exp - $(date +%s) > 2 * 86400 )); then
  echo "Installed build expires $(date -r "$exp"); nothing to do."
  exit 0
fi

git -C "$REPO" fetch -q origin main || { notify "Renewal failed: couldn't fetch origin/main."; exit 1; }
if [[ -d "$WT" ]]; then
  git -C "$WT" checkout -q --detach origin/main
else
  git -C "$REPO" worktree add -q --detach "$WT" origin/main
fi || { notify "Renewal failed: couldn't check out origin/main."; exit 1; }
cp "$REPO/.signing.local" "$WT/.signing.local"

"$WT/scripts/install-device.sh"
status=$?
# install-device.sh can fall back to a stale build, so trust only a fresh expiry.
if (( status == 0 )) && exp="$(expiry_secs "$WT/$APP_REL")" && (( exp - $(date +%s) > 5 * 86400 )); then
  notify "Renewed on your phone. Expires $(date -r "$exp" "+%a %b %-d")."
else
  notify "Renewal failed. Is the iPhone on Wi-Fi and unlocked? Retrying tomorrow."
  exit 1
fi
