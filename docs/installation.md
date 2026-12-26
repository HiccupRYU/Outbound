# Installation

Requirements: Linux server (Debian/Ubuntu recommended), root, WireGuard, Python 3, curl.

```bash
curl -fsSL https://raw.githubusercontent.com/HiccupRYU/Outbound/main/wg-manager-with-panel.sh -o wg-manager-with-panel.sh
sudo bash wg-manager-with-panel.sh
sudo outbound
```

The installer creates the `outbound` command (`wgm` also works) and auto-updates the web panel if already installed, keeping its URL, login code, port and tunnels. Install WireGuard itself from menu **8 System** if needed.
