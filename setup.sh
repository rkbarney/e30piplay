#!/bin/bash
# =============================================================================
# S52 v2 — CarPlay-first dash for the E30 (Raspberry Pi 5)
#
# One job: boot straight into CarPlay (LIVI + Carlinkit dongle), full-screen,
# and keep it there. No Chromium kiosk, no window swapping, no side services.
#
# 1. Flash Raspberry Pi OS Lite (64-bit, Trixie) with SSH + hostname s52.
# 2. git clone -b v2-carplay-first https://github.com/rkbarney/e30piplay ~/e30piplay
# 3. cd ~/e30piplay && bash setup.sh && sudo reboot
#
# Safe to re-run. Options (defaults shown):
#   S52_DISPLAY_ROTATE=1   # 0 normal, 1 = 90° CW, 2 = 180°, 3 = 270°
#   S52_SKIP_LIVI=0        # 1 = don't download LIVI (offline re-run)
# =============================================================================
set -euo pipefail

SERVICE_USER="$USER"
S52_UID="$(id -u)"
S52_DISPLAY_ROTATE="${S52_DISPLAY_ROTATE:-1}"
S52_SKIP_LIVI="${S52_SKIP_LIVI:-0}"
REPO="$(cd "$(dirname -- "${BASH_SOURCE[0]:-$0}")" && pwd)"

[[ -f /etc/debian_version ]] || { echo "Run this on the Pi (Raspberry Pi OS)." >&2; exit 1; }
[[ "$SERVICE_USER" != root ]] || { echo "Run as your normal user, not root/sudo." >&2; exit 1; }

. /etc/os-release
echo "=== S52 v2 setup — ${PRETTY_NAME:-unknown} ==="
if [[ "${VERSION_CODENAME:-}" != trixie ]]; then
  echo "!! LIVI's hardware video decode needs Raspberry Pi OS Trixie; this is '${VERSION_CODENAME:-?}'."
  echo "   Re-flash with the current Raspberry Pi OS Lite (64-bit). Continuing in 10s — Ctrl-C to stop."
  sleep 10
fi

# ── 1. Packages ──────────────────────────────────────────────────────────────
echo "[1/7] Packages…"
sudo apt-get update -qq
sudo apt-get install -y -qq \
  labwc seatd swaybg wtype wlr-randr \
  pipewire pipewire-pulse wireplumber pulseaudio-utils alsa-utils \
  curl jq git openssh-server avahi-daemon python3
sudo systemctl enable --now ssh avahi-daemon seatd

# ── 2. Boot config: rotation + full USB current for the dongle ───────────────
echo "[2/7] /boot/firmware/config.txt…"
CONFIG=/boot/firmware/config.txt
[[ -f "$CONFIG" ]] || CONFIG=/boot/config.txt
sudo sed -i '/^# --- S52 e30piplay begin/,/^# --- S52 e30piplay end/d' "$CONFIG"
sudo sed -i '/^display_rotate=/d; /^usb_max_current_enable=/d' "$CONFIG"
# usb_max_current_enable=1: the car's 5V/5A buck has no USB-PD handshake, so
# without this the Pi caps USB current and the dongle drops off USB when video
# ramps up — the #1 cause of "searching for dongle" in v1.
sudo tee -a "$CONFIG" >/dev/null <<EOF

# --- S52 e30piplay begin (managed by setup.sh)
display_rotate=${S52_DISPLAY_ROTATE}
usb_max_current_enable=1
# --- S52 e30piplay end
EOF

# ── 3. Carlinkit USB access + user groups ────────────────────────────────────
echo "[3/7] Carlinkit udev rule + groups…"
sudo tee /etc/udev/rules.d/99-carlinkit.rules >/dev/null <<'UDEV'
SUBSYSTEM=="usb", ATTRS{idVendor}=="1314", ATTRS{idProduct}=="152*", MODE="0660", GROUP="plugdev"
UDEV
sudo udevadm control --reload-rules
sudo usermod -aG plugdev,video,render,input,audio "$SERVICE_USER"
getent group seat >/dev/null && sudo usermod -aG seat "$SERVICE_USER"
sudo loginctl enable-linger "$SERVICE_USER"
sudo systemctl start "user@${S52_UID}.service" 2>/dev/null || true

# Keep logs across reboots so a drive can be reviewed at home
# (scripts/s52-drive-report.sh -1). Capped so the SD card can't fill up.
sudo mkdir -p /var/log/journal /etc/systemd/journald.conf.d
sudo tee /etc/systemd/journald.conf.d/s52.conf >/dev/null <<'JOURNAL'
[Journal]
Storage=persistent
SystemMaxUse=200M
JOURNAL
sudo systemctl restart systemd-journald

# ── 4. LIVI (CarPlay receiver) ───────────────────────────────────────────────
if [[ "$S52_SKIP_LIVI" == 1 ]]; then
  echo "[4/7] Skipping LIVI download (S52_SKIP_LIVI=1)."
else
  echo "[4/7] LIVI…"
  bash "$REPO/scripts/s52-install-livi.sh"
fi

# ── 5. Audio → USB DAC → Kenwood AUX ─────────────────────────────────────────
echo "[5/7] Audio defaults (USB DAC)…"
sudo -u "$SERVICE_USER" env XDG_RUNTIME_DIR="/run/user/${S52_UID}" \
  systemctl --user enable --now pipewire pipewire-pulse wireplumber 2>/dev/null || true
for _ in $(seq 1 15); do [[ -S "/run/user/${S52_UID}/pulse/native" ]] && break; sleep 1; done
XDG_RUNTIME_DIR="/run/user/${S52_UID}" bash "$REPO/scripts/pi-audio-usb-default.sh" \
  || echo "    (USB DAC not found yet — plug it in, then: bash $REPO/scripts/pi-audio-usb-default.sh)"
bash "$REPO/scripts/s52-apply-livi-config.sh" || true

# ── 6. labwc session: autostart LIVI full-screen ─────────────────────────────
echo "[6/7] labwc config + s52-kiosk service…"
mkdir -p "$HOME/.config/labwc"
install -m 755 "$REPO/scripts/s52-labwc-autostart.sh" "$HOME/.config/labwc/autostart"
install -m 644 "$REPO/scripts/s52-labwc-rc.xml" "$HOME/.config/labwc/rc.xml"

sudo tee /etc/systemd/system/s52-kiosk.service >/dev/null <<SERVICE
[Unit]
Description=S52 dash (labwc + LIVI CarPlay, full-screen)
# Wait for the boot splash to release the display, and restart with seatd so
# labwc never sits frozen without a seat.
After=plymouth-quit-wait.service seatd.service
PartOf=seatd.service

[Service]
User=${SERVICE_USER}
Group=${SERVICE_USER}
SupplementaryGroups=video render input plugdev audio
Environment=XDG_RUNTIME_DIR=/run/user/${S52_UID}
Environment=WLR_BACKENDS=drm,libinput
ExecStartPre=/bin/bash -c 'for i in {1..120}; do [[ -d /run/user/${S52_UID} ]] && exit 0; sleep 0.25; done; exit 1'
ExecStart=/usr/bin/labwc
Restart=on-failure
RestartSec=4

[Install]
WantedBy=multi-user.target
SERVICE

# Nothing else should paint the panel: no console login, no wait-for-network.
sudo systemctl disable getty@tty1.service NetworkManager-wait-online.service 2>/dev/null || true

# ── 7. Retire v1 services if this Pi ran the old build ───────────────────────
echo "[7/7] Removing v1 services (if present)…"
for unit in s52-cage-kiosk s52-carplay s52-spotify s52-hal-voice raspotify nginx; do
  sudo systemctl disable --now "$unit" 2>/dev/null || true
done
sudo rm -f /etc/systemd/system/s52-cage-kiosk.service /etc/systemd/system/s52-carplay.service \
  /etc/systemd/system/s52-spotify.service /etc/systemd/system/s52-hal-voice.service \
  /etc/sudoers.d/s52-carplay-launcher
rm -f "$HOME/.config/s52-carplay-receiver.env"

sudo systemctl daemon-reload
sudo systemctl enable s52-kiosk.service

cat <<EOF

=== Done. Reboot to start: sudo reboot ===

  CarPlay comes up full-screen on boot. Pair the phone with the dongle as before.
  Restart the dash:   sudo systemctl restart s52-kiosk
  Live LIVI logs:     journalctl -t s52-carplay-app -f
  After a drive:      bash ~/e30piplay/scripts/s52-drive-report.sh -1
EOF
