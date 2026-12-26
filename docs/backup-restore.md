# Backup & restore

Menu **4 Backup & Restore** saves all settings in one file (tunnel configs, panel config, watchdog, sysctl choices).

⚠️ **Backups contain private keys.** Store them privately, never publish them.

Restore validates the archive first (no traversal, links, or unexpected files), backs up current configs before replacing anything, installs configs with `600` permissions, and restarts tunnels that were up.
