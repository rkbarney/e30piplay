#!/usr/bin/env bash
# Summarize how CarPlay behaved on the last drive (current boot by default).
#
#   bash ~/e30piplay/scripts/s52-drive-report.sh        # this boot
#   bash ~/e30piplay/scripts/s52-drive-report.sh -1     # previous boot (last drive)
#
# Answers the one question v2 exists to settle: did the dongle link drop, and
# if so, was it the USB power/link (below the app) or LIVI itself?
# Needs the persistent journal that setup.sh turns on, so earlier boots survive.
set -uo pipefail

BOOT="${1:-0}"
J=(journalctl -b "${BOOT}" --no-pager -o short-monotonic)

echo "=== S52 drive report (boot ${BOOT}) ==="
"${J[@]}" -n 1 -q >/dev/null 2>&1 || { echo "No journal for boot ${BOOT} (persistent journal on?)"; exit 1; }
first="$(journalctl -b "${BOOT}" --no-pager -o short-iso -q 2>/dev/null | head -1 | awk '{print $1}')"
last="$(journalctl -b "${BOOT}" --no-pager -o short-iso -q -n 1 2>/dev/null | awk '{print $1}')"
echo "Powered on: ${first}   last log: ${last}"

starts="$("${J[@]}" -t s52-carplay-app 2>/dev/null | grep -c 'S52 LIVI start #')"
echo
echo "LIVI starts this boot: ${starts:-0}   (1 = never crashed; more = LIVI exited and was respawned)"
"${J[@]}" -t s52-carplay-app 2>/dev/null | grep 'S52 LIVI exited' | tail -5

echo
echo "Carlinkit USB disconnects (kernel):"
usb="$("${J[@]}" -k 2>/dev/null | grep -iE 'usb .*disconnect|1314:152' )"
if [[ -n "${usb}" ]]; then echo "${usb}" | tail -10; else echo "  none"; fi

echo
echo "Under-voltage / throttling:"
uv="$("${J[@]}" -k 2>/dev/null | grep -iE 'under-?voltage|over-?current')"
if [[ -n "${uv}" ]]; then echo "${uv}" | tail -5; else echo "  none logged"; fi
if [[ "${BOOT}" == "0" ]] && command -v vcgencmd >/dev/null 2>&1; then
  echo "  vcgencmd get_throttled: $(vcgencmd get_throttled)   (0x0 = clean)"
fi

echo
echo "LIVI errors / disconnect lines (last 15):"
"${J[@]}" -t s52-carplay-app 2>/dev/null | grep -iE 'error|disconnect|unplug|timeout|fail' | tail -15 || true

cat <<'EOF'

How to read this:
  USB disconnects or under-voltage  -> power/USB problem below the app (fix wiring, port, buck).
  LIVI starts > 1, no USB drops     -> LIVI itself crashed; send the error lines upstream.
  Neither, but CarPlay froze        -> phone<->dongle Wi-Fi link; try channel/band, or go dongle-free.
EOF
