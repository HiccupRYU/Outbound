# How Outbound works

Outbound turns one Linux server into a **multi-exit** machine: many
WireGuard tunnels can be up at the same time, each with its own exit
(country/provider), and each application or Xray outbound chooses which
exit its traffic leaves through. The tunnels themselves run in the
**kernel**; Outbound is the management layer around them — a Bash CLI
plus a single-file Python web panel.

## The idea in one picture

```
                        ┌─ table 101 ─▶ wg-CH ──▶ exit in Switzerland
Xray / app ──fwmark 101─┤
                        └─ tunnel down? blackhole route drops the traffic

Xray / app ──fwmark 102──▶ table 102 ─▶ wg-NL ──▶ exit in Netherlands
Xray / app ──fwmark 103──▶ table 103 ─▶ wg-JP ──▶ exit in Japan

Everything without a mark ──▶ main routing table ──▶ server's normal connection
```

Three kernel mechanisms do the real work:

1. **WireGuard interfaces** — one interface per tunnel (`wg-CH`,
   `wg-NL`, …), created by `wg-quick` from configs in
   `/etc/wireguard/*.conf`. Encryption and transport happen in the
   WireGuard kernel module, so throughput is kernel-speed.
2. **Policy routing** — each tunnel gets a unique **fwmark** and its
   own **routing table**. A packet carrying that mark is looked up in
   that tunnel's table only, never in the main table.
3. **Fail-closed blackhole** — each tunnel table also contains a
   blackhole default route (IPv4 and IPv6). If the tunnel interface
   is down, marked traffic is **dropped**, not sent out through the
   server's normal connection. No silent leak to the real IP.

## Step by step: adding a tunnel

1. You paste a WireGuard `.conf` (or upload the file) in the CLI
   **Setup** menu or the panel's **Add tunnel** wizard. One, bulk, or
   best-pick (paste several, Outbound tests and keeps the best).
2. Outbound validates the config: keys must be real base64 32-byte
   keys, the endpoint must have a valid host and port, placeholders
   are rejected, and a config whose **PrivateKey is already used by
   another tunnel is refused** (two interfaces sharing one identity
   would fight over handshakes).
3. It picks the **first free fwmark/table pair**, so tunnels never
   collide with each other or with marks already on the system.
4. It rewrites the config for multi-exit use: `Table = off` (so
   `wg-quick` does not touch the main routing table) plus `PostUp` /
   `PostDown` hooks that install and remove the policy rule, the
   tunnel-table routes, and the fail-closed blackhole.
5. The config is written to `/etc/wireguard/<name>.conf` with `600`
   permissions — private keys are never world-readable, and they are
   never sent to the browser by the panel.
6. `wg-quick up <name>` brings the interface up in the kernel and
   handshakes with the exit peer.
7. Outbound immediately tests the tunnel **through itself** (ping to
   a public anycast address via that interface) and reports the real
   state — see "Honest states" below.

## Step by step: traffic flow

1. An application decides to use an exit. With Xray, that means an
   outbound whose `sockopt.mark` equals the tunnel's fwmark —
   Outbound's **Outbounds** menu/panel card generates this JSON for
   every tunnel, ready to paste.
2. The kernel sees the mark and looks the packet up in that tunnel's
   routing table instead of the main table.
3. The table's route points into the WireGuard interface; the kernel
   encrypts the packet and sends it to the peer endpoint over the
   server's normal connection.
4. The exit server decrypts and forwards it; replies come back
   through the same tunnel and are delivered to the application.
5. If the tunnel is down or its route is gone, the blackhole route
   in the table drops the packet. The application sees a failure —
   it never silently falls back to the server's real IP.

Unmarked traffic (SSH, the panel itself, system updates) is
unaffected and uses the main table as usual. That is the key
difference from a "full tunnel" setup: Outbound never hijacks the
server's own connectivity, so you cannot lock yourself out by
starting a tunnel.

## How it runs on the server

| Piece | What it is | Where it lives |
| --- | --- | --- |
| CLI | Bash menu (`sudo outbound`, `sudo wgm` also works) | `/usr/local/bin/outbound` |
| Tunnel configs | One `.conf` per tunnel, `600` permissions | `/etc/wireguard/*.conf` |
| Tunnels | Kernel WireGuard interfaces via `wg-quick` | `wg-<name>` interfaces |
| Routing | fwmark + per-tunnel table + blackhole, installed by `PostUp`/`PostDown` hooks | kernel policy routing |
| Web panel | Single-file Python 3 (stdlib only, no dependencies), embedded in the CLI script | `wgm-panel` systemd service, port 7788 by default |
| Panel data | Config, history database, audit log | `/etc/wireguard/.wgm-panel*` (`600`) |
| Watchdog | Bash check on a systemd timer; restarts tunnels with stale handshakes | systemd timer + service |
| Updates | Menu 9: backup → download from GitHub → verify → reinstall → restore | keeps panel URL/code/port and tunnels |

Installation is one script:

```bash
curl -fsSL https://raw.githubusercontent.com/HiccupRYU/Outbound/main/wg-manager-with-panel.sh -o wg-manager-with-panel.sh
sudo bash wg-manager-with-panel.sh
sudo outbound
```

Requirements: a Linux server (Debian/Ubuntu recommended), root,
WireGuard (`wg` / `wg-quick` — installable from menu **8 System**),
Python 3 for the panel, and `curl`. Re-running the script updates
the CLI and panel in place; tunnels, panel URL, login code and port
are preserved.

### Kernel vs userspace

- **Traffic: kernel.** WireGuard encryption, routing decisions and
  the blackhole drop all happen in the kernel. There is no userspace
  proxy in the data path, so per-packet overhead is just WireGuard's.
- **Management: userspace.** The Bash CLI, the Python panel and the
  watchdog only configure and observe. If the panel is stopped, the
  tunnels keep carrying traffic; if the CLI is never opened, nothing
  breaks.

### Honest states

An interface being "up" does not mean traffic flows — the peer can be
dead while the interface exists. Outbound therefore pings **through
each tunnel** on a schedule and combines ping replies, packet loss
and handshake age into one state:

- **Online** — replies coming back, loss under 20%, fresh handshake
- **Degraded** — loss 20–99% or an aging handshake
- **No reply** — 100% loss, or no handshake for over 3 minutes
- **Offline** — interface down
- **Checking…** — up, but no ping result yet (never shown as Online)

The same state drives the tunnel cards, health check, watchdog and
history, so every screen agrees. Pressing **Start** on a No-reply
tunnel performs a full restart and re-tests it.

### Xray integration

Menu **3 Outbounds** (and the panel's Outbounds card) prints one
Xray outbound JSON object per tunnel, with the correct `mark` for
that tunnel's table. Paste them into your Xray config and route by
outbound tag as usual — each tag exits in a different country. No
extra proxy process is needed between Xray and WireGuard; the mark
is the whole integration.

## How Outbound differs

### vs a plain single WireGuard outbound

The common hand-rolled setup — one `.conf`, `AllowedIPs = 0.0.0.0/0`,
maybe one fwmark — works until it doesn't:

| | Plain single outbound | Outbound |
| --- | --- | --- |
| Exits | One tunnel; adding a second means hand-allocating marks/tables and hoping they don't collide | Many tunnels at once, marks/tables allocated automatically, first-free |
| Tunnel dies | Traffic often falls back to the main connection and leaks the real IP, or blackholes everything including SSH | Fail-closed per tunnel: marked traffic drops, server and other tunnels unaffected |
| Server's own traffic | Full-tunnel configs can hijack the default route and lock you out | Main table untouched; only marked traffic enters tunnels |
| Duplicate keys | Nothing stops two configs sharing one PrivateKey | Refused at setup/replace time |
| Dead-but-up tunnel | Looks "connected" in `wg show` while carrying nothing | Ping-through-tunnel state: Online / Degraded / No reply |
| Replacing a config | Edit file, restart, re-check marks by hand | Replace flow keeps name/mark/table, validates, backs up, rolls back on failure |
| Recovery | Manual | Watchdog restarts stale tunnels; backup/restore of everything in one file |
| Visibility | `wg show` and guesswork | Panel + CLI: ping ms, loss, charts, logs with diagnosis, health check, link test |

### vs typical WireGuard managers

Most managers are built to run a WireGuard **server** for clients
(issuing client configs, QR codes, peer lists). Outbound is the
opposite direction: the server is a **client of many exits** at once,
and the job is choosing, per application, which exit traffic leaves
through. Concretely that means per-tunnel routing tables and marks
instead of one shared table, fail-closed behaviour instead of
best-effort, health measured through the tunnel instead of interface
state, and Xray outbounds as a first-class output. The CLI and the
web panel are two views of the same state — anything you can do in
one, you can do in the other.

## Safety notes

- Backups contain private keys — treat a backup file like a password.
- The panel is protected by a secret URL path plus a login code; its
  terminal is a root shell, so the code is as powerful as SSH.
  Prefer HTTPS (menu 7 → Certificate) or an SSH tunnel.
- Private keys never appear in panel API responses or generated
  Xray JSON.
