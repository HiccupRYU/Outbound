# Changelog

## 2.0.7
- CLI menu highlight: dark olive bar with yellow left edge and yellow [n] bracket (white bold label, gray description)

## 2.0.6
- Fix: login password eye toggle is icon-only inside the field (no boxed border/background), 44px tap target

## 2.0.5
- Fix: after a successful Update the CLI restarts itself into the new version (no need to close and reopen); non-TTY runs print a reopen hint instead
- Version displays now use the v prefix (Outbound v2.0.5) in the CLI banner and panel Server info

## 2.0.4
- Main menu: Web Panel is now 5, Watchdog is now 7 (word commands unchanged)

## 2.0.3
- Uniform CLI line spacing in submenus (one blank after header, status rows consecutive, one blank before menu items)

## 2.0.2
- Fix: Update menu falls back to the main branch (raw VERSION + script, with confirm) when no GitHub release is published, instead of failing the update check

## 2.0.1
- Removed horizontal rule lines from CLI status boxes
- Docs: how tunnels work, kernel vs userspace, difference vs plain WireGuard outbound
- Repo: hero banner, badges, docs/, Persian README, CONTRIBUTORS

## 2.0.0
- Outbound CLI: arrow-key navigation, digit jump, blue accent theme
- Web panel: Liquid Glass UI, floating bottom dock, live ping, traffic history charts
- Backup & Restore with safety checks, GitHub Update menu with backup + verification
- Watchdog, Optimize (BBR/tuning), compact routing check
- Hardening: validation, locking, rate limits, atomic writes, no key leaks
