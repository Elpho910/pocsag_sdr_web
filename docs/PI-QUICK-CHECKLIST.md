# Raspberry Pi Pager SDR Quick Checklist

Use this for a fast first-time deploy on a fresh Raspberry Pi.

## Updating an existing club install

If the Pi already has this project installed and you only want the newer GUI/features:

```bash
cd /path/to/pocsag_sdr_web
git pull --ff-only
sudo ./scripts/update-ui.sh
```

This requires curl. For full upgrades see [operations](OPERATIONS.md). Then hard-refresh the browser page so the new JavaScript is loaded.

## 1. Install the project

```bash
sudo apt-get install -y git
git clone https://github.com/Elpho910/pocsag_sdr_web.git
cd pocsag_sdr_web
sudo ./scripts/install.sh
```

## 2. Plug in the RTL-SDR and confirm the OS sees it

```bash
lsusb
rtl_test -t
```

Expected pattern from `rtl_test -t`:

```text
Found 1 device(s):
  0:  Generic, RTL2832U, SN: ...
```

The number at the start is the SDR index to use in config.

- first dongle: `RTL_DEVICE=0`
- second dongle: `RTL_DEVICE=1`

## 3. If `rtl_test` says the device is busy

If the decode service is already running, stop it first:

```bash
sudo systemctl stop pager-decode
rtl_test -t
sudo systemctl start pager-decode
```

If you see `usb_claim_interface error -6`, that often means the dongle is already in use, not that it is dead.

## 4. Edit the pager config

```bash
sudo nano /etc/pager-sdr-web/pager.env
```

Minimum values to check:

```bash
RTL_DEVICE=0
RTL_FREQUENCY=148.7125M
RTL_GAIN=
RTL_SAMPLE_RATE=22050
DEDUP_WINDOW=60
```

Notes:
- `RTL_GAIN=` blank = automatic gain
- `POCSAG_MODES` must be quoted, e.g. `POCSAG_MODES="POCSAG512 POCSAG1200 POCSAG2400"`
- set `RTL_DEVICE` to the index reported by `rtl_test`

## 5. If Raspberry Pi/Debian DVB drivers grab the dongle

Create the blacklist file:

```bash
sudo tee /etc/modprobe.d/rtl-sdr-blacklist.conf >/dev/null <<'EOF'
blacklist dvb_usb_rtl28xxu
blacklist rtl2832
blacklist rtl2830
EOF
sudo reboot
```

After reboot, run:

```bash
rtl_test -t
```

## 6. Start and verify services

```bash
sudo systemctl status pager-decode pager-health.timer nginx --no-pager
curl -fsS http://127.0.0.1:8000/ >/dev/null && echo UI_OK
curl -fsS http://127.0.0.1:8000/data/health.json
```

## 7. Useful live checks

```bash
sudo journalctl -u pager-decode -f
sudo systemctl restart pager-decode
sudo nginx -t && sudo systemctl reload nginx
pidof rtl_fm
pidof multimon-ng
```

## 8. Quick triage

### UI loads but no messages

```bash
sudo systemctl status pager-decode
sudo journalctl -u pager-decode -n 100 --no-pager
```

Check:
- `rtl_fm` installed
- `multimon-ng` installed
- correct `RTL_DEVICE`
- correct `RTL_FREQUENCY`

### Health looks bad or stale

```bash
cat /var/lib/pager/health.json
sudo systemctl status pager-health.timer --no-pager
```

### Port 8000 conflict

Update the nginx site config and reload nginx.

## 9. Best-order workflow for a new Pi

```bash
lsusb
rtl_test -t
sudo nano /etc/pager-sdr-web/pager.env
sudo systemctl restart pager-decode
curl -fsS http://127.0.0.1:8000/data/health.json
sudo journalctl -u pager-decode -n 50 --no-pager
```
