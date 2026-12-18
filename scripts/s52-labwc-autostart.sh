#!/bin/sh
# labwc autostart for the S52 v2 dash: CarPlay (LIVI) is the ONLY app.
#
# labwc runs this as `sh autostart` (it ignores the shebang), so keep it POSIX sh.
#
# v1 pre-loaded the receiver MINIMIZED behind a Chromium kiosk and swapped
# windows with wlrctl on `+`. A hidden Electron window can throttle its own
# work, and the swap logic was the source of most stuck/ghost-window bugs.
# v2 has no kiosk and no swapping: LIVI maps full-screen at boot and stays there.
#
# Every LIVI (re)start is logged to the journal with tag s52-carplay-app so a
# drive can be measured afterwards: bash ~/e30piplay/scripts/s52-drive-report.sh

exec >>/tmp/s52-labwc-autostart.log 2>&1
echo "[$(date)] labwc autostart (v2, CarPlay-only)"

LIVI_LAUNCHER="${S52_LIVI_LAUNCHER:-${HOME}/.local/bin/s52-livi}"
START_DELAY="${S52_CARPLAY_START_DELAY:-2}"

# Solid black background so nothing flashes behind LIVI while it starts.
if command -v swaybg >/dev/null 2>&1; then
  swaybg --color '#000000' >/dev/null 2>&1 &
fi

# labwc paints a cursor at screen centre until the first input event. Hide it
# via the A-W-h keybind in rc.xml (labwc only exposes HideCursor as a keybind).
if command -v wtype >/dev/null 2>&1; then
  (
    for _d in 1 5 15; do
      sleep "${_d}"
      wtype -M alt -M logo -P h -p h -m logo -m alt 2>/dev/null || true
    done
  ) &
fi

if [ ! -x "${LIVI_LAUNCHER}" ]; then
  echo "[$(date)] ${LIVI_LAUNCHER} missing; run scripts/s52-install-livi.sh" >&2
  exit 0
fi

(
  sleep "${START_DELAY}"
  AUDIO_ENV="${HOME}/.config/s52-carplay-audio.env"
  # shellcheck disable=SC1090
  [ -f "${AUDIO_ENV}" ] && . "${AUDIO_ENV}"
  USB_ALSA_CARD="${ALSA_CARD:-${S52_USB_ALSA_CARD:-Audio}}"
  n=0
  while true; do
    n=$((n + 1))
    # USB DACs can come up muted (the "Extension Unit" control defaults off).
    if command -v amixer >/dev/null 2>&1; then
      for ctl in Speaker PCM; do
        amixer -c "${USB_ALSA_CARD}" sset "${ctl}" 100% unmute >/dev/null 2>&1 || true
      done
      amixer -c "${USB_ALSA_CARD}" sset 'Extension Unit' on >/dev/null 2>&1 || true
      for ctl in Capture 'Mic Capture' Mic; do
        amixer -c "${USB_ALSA_CARD}" sset "${ctl}" 90% cap >/dev/null 2>&1 || true
      done
    fi
    echo "S52 LIVI start #${n}" | systemd-cat -t s52-carplay-app 2>/dev/null || true
    # LIVI ships a nested compositor; the kiosk unit's WLR_BACKENDS=drm would
    # make it try to grab DRM and crash-loop, so point it at labwc instead.
    WLR_BACKENDS=wayland "${LIVI_LAUNCHER}" 2>&1 \
      | { if command -v systemd-cat >/dev/null 2>&1; then systemd-cat -t s52-carplay-app; else cat >>/tmp/livi.log; fi; } || true
    echo "S52 LIVI exited (start #${n}); respawning in 3s" | systemd-cat -t s52-carplay-app 2>/dev/null || true
    sleep 3
  done
) &
