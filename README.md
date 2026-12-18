# e30piplay v2 — CarPlay-first dash (S52 Solutions)

Raspberry Pi 5 + Waveshare 2.8" touchscreen in the E30's clock opening, running
**CarPlay and maps so the phone stays in your pocket.**

v2 does one thing: boot straight into CarPlay, full-screen, and stay there.

```
[iPhone] ──wireless──► [Carlinkit dongle] ──USB──► [Pi 5: labwc → LIVI, full-screen]
                                                       ├─ HDMI → 2.8" panel
                                                       └─ USB DAC → Kenwood AUX (+ PC mic for calls/Siri)
```

## What changed from v1 (and why)

v1 was a React clock UI in a Chromium kiosk, with the CarPlay app loaded
**minimized** behind it and swapped in by `+`. CarPlay kept dropping and needing
a manual restart, with both react-carplay and LIVI.

| v1 | v2 |
|---|---|
| Chromium kiosk + CarPlay app hidden behind it, swapped by wlrctl | LIVI is the only window, maximized at boot, never hidden |
| react-carplay (CPU-painted video) **and** LIVI, A/B flag | LIVI only, GPU video decode |
| HAL voice, Spotify, games, Wi-Fi/BT managers, on-screen OTA | Removed (still on `main`) |
| ~12,000 lines, 921-line setup.sh | a few hundred lines of shell |
| Drops were guesswork | Persistent logs + `s52-drive-report.sh` say *why* it dropped |

The clock faces and React UI are still on `main`. Clock/gauges (MS41 live data
from the OBD port) come back later as an add-on that can never take the
screen away from CarPlay.

## Install (fresh SD card)

1. **Raspberry Pi Imager** → Raspberry Pi OS **Lite (64-bit)** — the current
   release is Trixie, which LIVI needs for hardware video decode. In the gear
   menu: hostname `s52`, user `admin`, your SSH key, and home Wi-Fi (for setup only).
2. Boot, then:

   ```bash
   ssh admin@s52.local
   sudo apt update && sudo apt install -y git
   git clone -b v2-carplay-first https://github.com/rkbarney/e30piplay ~/e30piplay
   cd ~/e30piplay && bash setup.sh
   sudo reboot
   ```

3. Plug the **Carlinkit straight into a Pi USB port** (not the USB 3 hub — its
   2.4 GHz noise hurts the dongle's radio). It comes up on CarPlay; pair the
   iPhone as before.

Upgrading the existing card instead of re-flashing works too: `git fetch && git
checkout v2-carplay-first && bash setup.sh && sudo reboot`. setup.sh disables
the v1 services. Re-flashing is cleaner.

## Dongle checklist (from v1's hard-won notes)

- `usb_max_current_enable=1` in `/boot/firmware/config.txt` (setup.sh sets it).
- LIVI `wifiType: "5ghz"` (in `scripts/s52-livi-config.json`) matches the dongle.
- Dongle web UI → 5 GHz **channel 149**.
- iPhone **Personal Hotspot off**.

Details and the dongle web-UI steps: `docs/carlinkit-dongle-reference.md`.

## After a drive

```bash
ssh admin@s52.local 'bash ~/e30piplay/scripts/s52-drive-report.sh -1'
```

`-1` = the previous power-on (the drive). It reports how many times LIVI was
restarted, any Carlinkit USB disconnects, under-voltage, and LIVI error lines,
and tells you which layer failed:

- **USB disconnects / under-voltage** → power or wiring (buck, port, cable).
- **LIVI restarted, no USB drops** → LIVI crashed; the error lines go upstream.
- **Neither, but CarPlay froze** → phone↔dongle Wi-Fi. Next step is dongle-free
  native CarPlay (LIVI + an Apple MFi auth chip on the Pi's I²C bus).

## Everyday commands

| | |
|---|---|
| Restart the dash | `sudo systemctl restart s52-kiosk` |
| Live CarPlay logs | `journalctl -t s52-carplay-app -f` |
| Update LIVI | `bash ~/e30piplay/scripts/s52-install-livi.sh` |
| Change screen size / fps / audio delay | edit `scripts/s52-livi-config.json`, then `bash scripts/s52-apply-livi-config.sh` |
| Re-detect the USB DAC | `bash ~/e30piplay/scripts/pi-audio-usb-default.sh` |
| Fan always on | `bash ~/e30piplay/scripts/s52-install-pi5-fan.sh` |

## Files

```
setup.sh                         one-shot installer (safe to re-run)
scripts/s52-labwc-autostart.sh   starts LIVI full-screen, respawns + logs it
scripts/s52-labwc-rc.xml         window rule: LIVI maximized, no title bar
scripts/s52-install-livi.sh      downloads/updates the LIVI AppImage
scripts/s52-livi-config.json     LIVI settings for the 480×640 panel
scripts/s52-apply-livi-config.sh merges those settings + audio device into LIVI
scripts/pi-audio-usb-default.sh  points audio at the USB DAC
scripts/s52-drive-report.sh      what happened on the last drive
```
