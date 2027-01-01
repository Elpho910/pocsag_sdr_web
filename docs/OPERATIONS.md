# Operating the pager feed

## Choose the update path

Use a trusted checkout and back up the running configuration, web root, scripts, service units, nginx sites and log history before a full upgrade. Keep backups outside the document root. The installer is for Debian hosts running systemd. It expects nginx on port 8000, /var/www/pager-ui and /var/lib/pager. Restrict client access to intended viewers. The default site serves the complete log without authentication.

- **UI only** — Run `git pull --ff-only` and `sudo ./scripts/update-ui.sh`. Install curl first. The updater saves a private backup under /var/backups, replaces each file atomically, checks both files through localhost and restores both on a verification failure. Refresh existing tabs. A customized page will be replaced. Diff and merge customizations first. UI_TARGET_DIR, UI_BACKUP_DIR and UI_BASE_URL override staging locations.
- **Fresh installation** — Install git, clone the repo and run `sudo ./scripts/install.sh` from a regular user's checkout. To choose a service account explicitly, use `sudo PAGER_USER=receiver ./scripts/install.sh`. Create it first with a home directory and access to the receiver. The primary group is used.
- **Full packaged upgrade** — Run the installer during a maintenance window. It preserves the service user and configuration contents, installs dependencies, refreshes scripts, units, rotation policy, nginx and UI, and restarts decoding. Existing configuration is made root-owned with mode 0600. Review any previously writable file before upgrading. If edited files have diverged, merge them before running the installer. The installer backs out an invalid nginx site. A full installation is not transactional. Restore saved files and ownership, reload systemd, check nginx and restart the affected services if rolling back.
- **Legacy inline decoder or existing site on port 8000** — Use the UI-only path. A full install refuses an inline decoder or a conflicting enabled site. Record the running receiver arguments and user, compare scripts, keep a single nginx site and test migration off the production host first. Keep the existing receiver running until a planned cutover. Do not enable an old UDP feeder alongside it.

## Receiver configuration

systemd reads /etc/pager-sdr-web/pager.env as data. Do not add shell commands. Maintain one assignment per setting. Restart pager-decode after an intentional configuration change. The package uses fixed runtime paths and port. Old account, path and web metadata entries do not redirect the service. Review non-default paths manually. systemd handles retries after two seconds.

| Setting | Portable default | Reference profile |
| --- | --- | --- |
| RTL_DEVICE | 0 | 0 |
| RTL_FREQUENCY | 148.7125M | 148.7125M |
| RTL_SAMPLE_RATE | 22050 | 22050 |
| RTL_GAIN | automatic | 24 |
| RTL_PPM | device default | 1 |
| RTL_FIR_SIZE | 0 | 9 |
| RTL_ATAN_MODE | fast | std |
| BCH_LEVEL | 1 | 1 |

See [pi-reference.env](../config/pi-reference.env) for an example from a working receiver. Merge only the desired settings. Frequency correction and gain depend on the device. RTL_AGC_MODE and MULTIMON_BATCH remain accepted as fallbacks for RTL_ATAN_MODE and BCH_LEVEL respectively. The former selects discriminator math and the latter controls BCH correction. Neither name describes automatic gain or batching. Keep the list of POCSAG modes quoted. DEDUP_WINDOW defaults to 60 seconds.

## Traffic, health and retention

nginx must preserve byte ranges and Content-Length on /data/messages.log. Verify with `curl -sSI -H 'Range: bytes=-128' http://localhost:8000/data/messages.log` on a nonempty log. Expect HTTP 206. The page requests at most 256 KiB per range, checks a 128-byte overlap, and displays up to 400 complete lines. After rotation, an open page keeps recent lines in memory until newer messages replace them. A new tab starts from the current file. Clients should refresh after upgrading. Never cache these endpoints in a reverse proxy.

The unprivileged health writer replaces health.json atomically every 20 seconds. A stale badge after 75 seconds indicates a missing snapshot update. Check the timer, service journal and permissions. A running receiver may be quiet. On unified cgroups, the process check expects the standard system.slice/pager-decode.service.

The package rotates messages.log and append-only rtl_fm.err daily, retaining 14 rotations with delayed compression. Verify that logrotate.timer or an equivalent daily job is active. Check `sudo logrotate -d /etc/logrotate.d/pager-messages` and inspect the journal after the first scheduled rotation. copytruncate preserves the open writer but can lose writes between copy and truncation. Archive important history separately. For an older non-append stderr stream, rotate only the message log until the next planned receiver migration.

## Reproduce the checks

From the repository root, use Python 3 and Node 20 or newer. The UI tests use a temporary loopback server. The optional Docker test uses real nginx, logrotate and systemd unit validation on Debian 13. Its package check and service-manager shim stand in for apt installation and PID 1 inside the test container. No host mounts, SDR or live data are required.

```sh
python3 -B -m unittest discover -s tests
node tests/feed.cjs
node tests/truncation.cjs
docker build -t pager-audit:local - < tests/Dockerfile
tar cf - scripts config tests systemd web nginx logrotate | docker run --rm -i --network none --workdir /app -e PAGER_TEST_CONTAINER=1 pager-audit:local bash -c 'tar xf - && bash tests/debian.sh'
```
