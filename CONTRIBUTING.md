# Contributing

Thanks for helping improve Outbound.

- Keep changes focused; one topic per pull request.
- Test CLI changes in a VM or with mocked `wg`/`systemctl` — never against production tunnels first.
- Run `bash -n wg-manager-with-panel.sh` and `python3 -m py_compile wgm-panel.py` before submitting.
- Never commit real tunnel configs, private keys, panel login codes, or server IPs.
- The panel is embedded in the script; keep `wgm-panel.py` and the embedded copy in sync.
