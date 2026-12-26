# Troubleshooting

- **Tunnel shows No reply** — check endpoint/key with your provider, then Manage → Restart or Replace with a fresh config.
- **Check reports leak / no blackhole** — old config; run `migrate` in the CLI.
- **Charts 24h/7d/30d look identical** — history is still collecting; windows unlock after 24h / 7d of data.
- **Panel won't open** — CLI menu 7 shows status/URL/code; check `systemctl status wgm-panel` and your firewall for the panel port.
- **Forgot login code** — menu 7 → New Login Code.
- **Upload grayed out on iPhone** — update to the latest version; any file type is accepted and validated after reading.
