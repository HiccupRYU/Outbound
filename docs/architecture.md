# Architecture

> For the full walkthrough — tunnel lifecycle, traffic flow, how it
> runs on the server, and how it differs from a plain WireGuard
> outbound — see [How Outbound works](how-it-works.md).

- **CLI** (`wg-manager-with-panel.sh`) — Bash menu managing `/etc/wireguard/*.conf`. Each tunnel gets a unique fwmark + routing table with fail-closed blackhole routes (IPv4 + IPv6), so marked traffic can only exit via its tunnel.
- **Web panel** (`wgm-panel.py`) — single-file Python 3 stdlib server, embedded gzip+base64 in the CLI script and installed as `wgm-panel` systemd service. Secret URL path + login code, rate limiting, CSRF, history sampler in SQLite.
- **Watchdog** — timer that restarts tunnels with stale handshakes.
- **Update** — GitHub release download with backup, verification, reinstall and restore.


## Kernel vs userspace

- **Traffic:** kernel — WireGuard kernel module via `wg-quick`, kernel policy routing (fwmark + per-tunnel tables, fail-closed blackhole).
- **Management:** userspace — Bash CLI, Python 3 stdlib web panel, Bash watchdog on a systemd timer.

## How a tunnel works

```
Xray / app ──fwmark──▶ routing table N ──▶ wg-<country> ──▶ WireGuard peer (exit)
                              │
                              └─ tunnel down? blackhole route drops traffic (fail-closed, no leak)
```

1. You paste a WireGuard `.conf`; Outbound assigns a unique fwmark + routing table.
2. `wg-quick` brings the interface up in the kernel; handshake with the exit peer.
3. Apps (Xray outbound with that fwmark) send traffic into table N, which routes only via that tunnel.
4. If the tunnel dies, the blackhole route drops marked traffic instead of leaking via the main connection.
5. Watchdog checks handshakes and restarts stale tunnels; panel pings through each tunnel and shows real state.
