# Architecture

- **CLI** (`wg-manager-with-panel.sh`) — Bash menu managing `/etc/wireguard/*.conf`. Each tunnel gets a unique fwmark + routing table with fail-closed blackhole routes (IPv4 + IPv6), so marked traffic can only exit via its tunnel.
- **Web panel** (`wgm-panel.py`) — single-file Python 3 stdlib server, embedded gzip+base64 in the CLI script and installed as `wgm-panel` systemd service. Secret URL path + login code, rate limiting, CSRF, history sampler in SQLite.
- **Watchdog** — timer that restarts tunnels with stale handshakes.
- **Update** — GitHub release download with backup, verification, reinstall and restore.


## Kernel vs userspace

- **Traffic:** kernel — WireGuard kernel module via `wg-quick`, kernel policy routing (fwmark + per-tunnel tables, fail-closed blackhole).
- **Management:** userspace — Bash CLI, Python 3 stdlib web panel, Bash watchdog on a systemd timer.
