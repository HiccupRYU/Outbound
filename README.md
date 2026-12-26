<div align="center">

```
   ██████╗ ██╗   ██╗████████╗██████╗  ██████╗ ██╗   ██╗███╗   ██╗██████╗
  ██╔═══██╗██║   ██║╚══██╔══╝██╔══██╗██╔═══██╗██║   ██║████╗  ██║██╔══██╗
  ██║   ██║██║   ██║   ██║   ██████╔╝██║   ██║██║   ██║██╔██╗ ██║██║  ██║
  ██║   ██║██║   ██║   ██║   ██╔══██╗██║   ██║██║   ██║██║╚██╗██║██║  ██║
  ╚██████╔╝╚██████╔╝   ██║   ██████╔╝╚██████╔╝╚██████╔╝██║ ╚████║██████╔╝
   ╚═════╝  ╚═════╝    ╚═╝   ╚═════╝  ╚═════╝  ╚═════╝ ╚═╝  ╚═══╝╚═════╝
```

# Outbound

**Multi-exit WireGuard tunnel manager with a web panel**

Run many WireGuard exits on one server, route marked traffic through the
exit you choose, and manage everything from a terminal menu or a browser.

![Version](https://img.shields.io/badge/version-2.0.0-blue)
![License](https://img.shields.io/badge/license-AGPL--3.0-blue)
![Platform](https://img.shields.io/badge/platform-Linux-lightgrey)
![WireGuard](https://img.shields.io/badge/WireGuard-required-orange)
[![GitHub stars](https://img.shields.io/github/stars/HiccupRYU/Outbound?style=social)](https://github.com/HiccupRYU/Outbound/stargazers)
[![GitHub downloads](https://img.shields.io/github/downloads/HiccupRYU/Outbound/total)](https://github.com/HiccupRYU/Outbound/releases)
[![GitHub release](https://img.shields.io/github/v/release/HiccupRYU/Outbound)](https://github.com/HiccupRYU/Outbound/releases)

[English](README.md) · [فارسی](README_FA.md) · [Quick Start](#quick-start) · [Features](#features) · [Documentation](#documentation) · [Changelog](CHANGELOG.md)

</div>

---

## Screenshots

### CLI

![Outbound CLI](screenshots/cli.svg)

### Web panel

<img src="screenshots/panel.svg" alt="Outbound web panel" width="380">

## What it does

Outbound turns one VPS into a multi-exit gateway. Each tunnel gets its own
fwmark and routing table, so applications (for example Xray outbounds) can
send traffic out through a specific country/exit just by marking it.
Routing is **fail-closed**: if a tunnel drops, its marked traffic hits a
blackhole route instead of leaking through the server's main connection,
for both IPv4 and IPv6.

## What's inside

| File | What it is |
|---|---|
| `wg-manager-with-panel.sh` | The whole product in one script: CLI + embedded web panel |
| `wgm-panel.py` | Web panel source (single-file Python 3, no dependencies) |
| `docs/` | Installation, CLI, panel, backup, update and troubleshooting guides |
| `screenshots/` | CLI and web panel screenshots |

## Quick Start

1. **Install**
   ```bash
   curl -fsSL https://raw.githubusercontent.com/HiccupRYU/Outbound/main/wg-manager-with-panel.sh -o wg-manager-with-panel.sh
   sudo bash wg-manager-with-panel.sh
   ```
2. **Add a tunnel** — `sudo outbound` → **1 Setup**, paste or upload a WireGuard `.conf`.
3. **Check routing** — type `check` in the CLI; every tunnel should show its exit IP with no leak warnings.
4. **Open the web panel** — menu **7 Web Panel** shows the panel URL and login code; open it in your browser and sign in.

## Features

| Area | Highlights |
|---|---|
| Tunnels | Setup one/bulk/best-pick, manage, replace, rename, health, link test |
| Routing | Per-tunnel fwmark + table, fail-closed blackhole IPv4/IPv6, Xray outbounds JSON |
| Web panel | Live ping/charts/history, logs + diagnosis, root terminal, dark/light + accents |
| Operations | Watchdog auto-reconnect, BBR/optimize, backup & restore, GitHub update, uninstall |
| Security | Secret path + login code, rate limit, CSRF, keys never sent to browser |


### CLI (`sudo outbound`)
- Arrow-key navigation with highlight, digit jump, and typed word commands
- **Setup** — add tunnels one by one, in bulk, or best-pick by ping;
  paste or upload `.conf` files
- **Manage** — status, start/stop/restart, rename, replace, logs, health
  check, link test, remove
- **Outbounds** — ready-to-paste Xray JSON for every tunnel
- **Backup & Restore** — all settings in one file, restore with safety checks
- **Watchdog** — auto-reconnect stale tunnels
- **Optimize** — BBR, fq qdisc, and sysctl buffer tuning
- **Web Panel** — port, login code, secret path, certificate, restart/stop
- **System** — install WireGuard, migrate old configs, routing check
- **Update** — update from GitHub with backup, verification, and restore
- **Uninstall** — complete clean removal (tunnel configs kept unless you say so)

### Web panel
- Liquid Glass UI, dark/light theme, six accent colors, mobile friendly
- Floating bottom navigation: Overview · Tunnels · Terminal · Manage
- Live ping (ms), loss, handshake, traffic charts (live / 24h / 7d / 30d),
  per-day history, uptime
- Honest tunnel states: Online / Degraded / No reply / Offline
- Add/replace tunnels with paste or file upload, validation included
- Logs with diagnosis, health check, link test, copy-for-report
- Built-in root terminal
- Server strip: CPU, memory, disk, swap, download/upload rates

## Install

Requirements: a Linux server (Debian/Ubuntu recommended), root access,
WireGuard (`wg` / `wg-quick`), Python 3 for the web panel, and `curl`.

```bash
curl -fsSL https://raw.githubusercontent.com/HiccupRYU/Outbound/main/wg-manager-with-panel.sh -o wg-manager-with-panel.sh
sudo bash wg-manager-with-panel.sh
sudo outbound
```

The installer sets up the `outbound` command (the old `wgm` name also
works). Open the **Web Panel** menu to install the panel and get its URL
and login code.

## Usage

```bash
sudo outbound
```

```
  01 ─ Setup               one, bulk or best-pick
  02 ─ Manage              tunnels, status, health, tests
  03 ─ Outbounds           Xray JSON for every tunnel
  04 ─ Backup & Restore    all settings in one file
  05 ─ Watchdog            auto-reconnect stale tunnels
  06 ─ Optimize            BBR, buffers, limits
  07 ─ Web Panel           link, login code, port
  08 ─ System              install, migrate, check
  09 ─ Update              latest version from GitHub
  10 ─ Uninstall           remove everything
  00 ─ Exit
```

Use ↑/↓ and Enter, type a number to jump the highlight, or type a word
command such as `setup`, `manage`, `backup`, `webpanel`, `check`,
`migrate`, or `update`.

### Updating
Re-run the install script, or use menu **9 Update**: it backs up your
configuration first, downloads the latest release from GitHub, verifies
it, reinstalls, restores your settings, and reports the result. The web
panel auto-updates with the script; your panel URL, login code, port,
and tunnels are kept.

## Documentation

- [Installation](docs/installation.md)
- [CLI menu](docs/cli-menu.md)
- [Web panel](docs/web-panel.md)
- [Backup & restore](docs/backup-restore.md)
- [Updates](docs/updates.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Architecture](docs/architecture.md)
- [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security policy](SECURITY.md)

## Star History

[![Star History Chart](https://api.star-history.com/svg?repos=HiccupRYU/Outbound&type=Date)](https://star-history.com/#HiccupRYU/Outbound&Date)

## Security notes

- The web panel is protected by a secret URL path plus a login code,
  rate-limited per IP, with CSRF protection on actions. Private keys are
  never sent to the browser.
- The panel terminal is a **root shell** — the login code is as powerful
  as SSH. Keep it secret, rotate it if it is ever exposed, and prefer
  HTTPS (menu 7 → Certificate) or an SSH tunnel over plain HTTP.
- ⚠️ **Backups contain private keys.** A backup file can impersonate
  every tunnel in it. Store backups somewhere private, never publish
  them, and treat them like passwords.
- Tunnel configs are stored in `/etc/wireguard` with `600` permissions.

## License

Outbound is free software licensed under the
[GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0).

Based on BackPack by Amin Mohammadi (AminMGMT) https://github.com/AminMGMT/BackPack

WireGuard is a registered trademark of Jason A.
Donenfeld; this project is not affiliated with the WireGuard project.
