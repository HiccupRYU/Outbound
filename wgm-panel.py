#!/usr/bin/env python3
"""
Outbound Web Panel — a BackPack-style web UI for Outbound 2.0.0.

Panel design adapted from BackPack by Amin Mohammadi (AminMGMT), AGPL-3.0
(https://github.com/AminMGMT/BackPack) — design tokens/layout adapted,
UI code written for Outbound.

Single-file, Python 3 standard library only. Run as root on the VPS:

    python3 wgm-panel.py            # start the panel (no URL path/code printed)
    python3 wgm-panel.py --show     # print the panel URL path + login code
    python3 wgm-panel.py --reset-code   # generate a new login code and print it

Options / environment:
    --port N            listen port        (env WGM_PORT,     default 7788; BackPack uses 7777)
    --bind ADDR         bind address       (env WGM_BIND,     default 0.0.0.0)
    --tls-cert FILE     TLS certificate    (env WGM_TLS_CERT)
    --tls-key  FILE     TLS private key    (env WGM_TLS_KEY)
    WGM_WG_DIR          WireGuard dir      (default /etc/wireguard)
    WGM_PANEL_CONFIG    panel config file  (default $WGM_WG_DIR/.wgm-panel.json)
    WGM_HISTORY_DB      chart history DB   (default <config dir>/.wgm-panel-history.db)
    WGM_PING_INTERVAL   auto-ping seconds  (default 30; 0 disables)
    WGM_SKIP_SYSTEM=1   test mode: skip wg-quick/systemctl/ip mutations (root-set env only)

Security model (mirrors BackPack): the panel lives under a random secret URL
path and opens with an 8-digit login code. The code is verified against a
salted SHA-256 hash in a chmod-600 config file; the plain code is also kept
in that file (code_plain) so the CLI can display it (--show / --info-json).
It is compared in constant time, rate-limited per IP and globally, and
exchanged for an HttpOnly SameSite=Strict session cookie. Every mutating
request (including backup download) also needs the per-session CSRF token.
PrivateKey / PresharedKey values are never sent in status/API JSON; the
explicit backup download does contain the tunnel .conf files (with keys).
"""
import argparse
import atexit
import contextlib
import math
import stat as statmod
import base64
import fcntl
import hashlib
import hmac
import io
import ipaddress
import json
import os
import pty
import re
import secrets
import shutil
import signal
import sqlite3
import socket
import ssl
import struct
import subprocess
import sys
import tarfile
import termios
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

VERSION = "2.0.0"  # aligned with Outbound 2.0.0
WG_DIR = os.environ.get("WGM_WG_DIR", "/etc/wireguard")
PANEL_CONFIG = os.environ.get("WGM_PANEL_CONFIG", os.path.join(WG_DIR, ".wgm-panel.json"))
IP_CACHE = os.path.join(WG_DIR, ".ip-country-cache")   # same cache Outbound uses
GEO_CACHE = os.path.join(WG_DIR, ".ip-info-cache")     # city/country/ISP, JSON
SKIP_SYSTEM = os.environ.get("WGM_SKIP_SYSTEM") == "1"
HISTORY_DB = os.environ.get(
    "WGM_HISTORY_DB",
    os.path.join(os.path.dirname(PANEL_CONFIG) or ".",
                 ".wgm-panel-history.db"))
try:
    HISTORY_INTERVAL = max(1, int(os.environ.get("WGM_HISTORY_INTERVAL", "60")))
except ValueError:
    HISTORY_INTERVAL = 60
HISTORY_RETENTION = 31 * 86400
HISTORY_WINDOWS = {"live": 120, "24h": 86400, "7d": 7 * 86400,
                   "30d": 30 * 86400}
try:
    PING_INTERVAL = max(0, int(os.environ.get("WGM_PING_INTERVAL", "30")))
except ValueError:
    PING_INTERVAL = 30
SESSION_TTL = 12 * 3600
NAME_RE = re.compile(r"^[a-zA-Z0-9_][a-zA-Z0-9_-]{0,14}$")
RESERVED = {"wgtest", "lo", "eth0", "wlan0", "docker0", "tailscale0"}
_mutation_lock = threading.RLock()   # serialize all tunnel mutations
_ping_sem = threading.BoundedSemaphore(4)
_check_sem = threading.BoundedSemaphore(2)
_listener = {"port": None, "bind": None, "tls": False}

# ---------------------------------------------------------------- config ----
def _fsync_dir(path):
    try:
        fd = os.open(path or ".", os.O_RDONLY)
        try:
            os.fsync(fd)
        finally:
            os.close(fd)
    except OSError:
        pass


def _atomic_write_bytes(path, data, mode=0o600):
    """Unique temp (O_EXCL|O_NOFOLLOW, mode) + fsync + replace + dir fsync."""
    parent = os.path.dirname(path) or "."
    os.makedirs(parent, exist_ok=True)
    for _ in range(20):
        tmp = os.path.join(parent, ".wgm-tmp-%s" % secrets.token_hex(8))
        try:
            fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL
                         | getattr(os, "O_NOFOLLOW", 0), mode)
            break
        except FileExistsError:
            continue
    else:
        raise OSError("could not create temp file")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, mode)
        os.replace(tmp, path)
        os.chmod(path, mode)
        _fsync_dir(parent)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


_cfg_flock_local = threading.local()


@contextlib.contextmanager
def _config_flock():
    """Cross-process flock for config load-modify-save (re-entrant)."""
    depth = getattr(_cfg_flock_local, "depth", 0)
    if depth:
        _cfg_flock_local.depth = depth + 1
        try:
            yield
        finally:
            _cfg_flock_local.depth = depth
        return
    parent = os.path.dirname(PANEL_CONFIG) or "."
    try:
        os.makedirs(parent, exist_ok=True)
        fd = os.open(PANEL_CONFIG + ".lock",
                     os.O_RDWR | os.O_CREAT | getattr(os, "O_NOFOLLOW", 0),
                     0o600)
    except OSError:
        yield
        return
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        _cfg_flock_local.depth = 1
        yield
    finally:
        _cfg_flock_local.depth = 0
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)

_cfg_lock = threading.RLock()
_cfg = None
_cfg_stamp = None          # (inode, mtime_ns, size) of PANEL_CONFIG as loaded
_AUTH_FIELDS = ("secret_path", "code_hash", "auth_epoch")
_LEGACY_AUTH_FIELDS = ("custom_hash", "custom_salt",
                       "totp_secret", "totp_enabled")


def _hash_code(salt, code):
    return hashlib.sha256((salt + ":" + code).encode()).hexdigest()


def _config_stamp():
    try:
        st = os.stat(PANEL_CONFIG)
        with open(PANEL_CONFIG, "rb") as f:
            digest = hashlib.sha256(f.read()).hexdigest()
    except FileNotFoundError:
        return None
    except OSError:
        return ("unreadable",)
    return (st.st_ino, st.st_mtime_ns, st.st_size, digest)


_SECRET_PATH_RE = re.compile(r"^[A-Za-z0-9_-]{8,64}$")
_HEX64_RE = re.compile(r"^[0-9a-f]{64}$")


def _config_valid(cfg):
    if not isinstance(cfg, dict):
        return False
    if not _SECRET_PATH_RE.match(str(cfg.get("secret_path") or "")):
        return False
    if not _HEX64_RE.match(str(cfg.get("code_hash") or "")):
        return False
    salt = cfg.get("salt")
    if not isinstance(salt, str) or not re.fullmatch(r"[0-9a-f]{16,64}", salt):
        return False
    plain = cfg.get("code_plain")
    if plain is not None and not (isinstance(plain, str)
                                  and re.fullmatch(r"\d{8}", plain)):
        return False
    epoch = cfg.get("auth_epoch", 1)
    if isinstance(epoch, bool) or not isinstance(epoch, int) or epoch < 1:
        return False
    port = cfg.get("port", 7788)
    if isinstance(port, bool) or not isinstance(port, int) \
            or not 1 <= port <= 65535:
        return False
    return True


def _preserve_corrupt_config(raw):
    """Keep the unreadable config bytes beside the regenerated one."""
    dest = PANEL_CONFIG + ".corrupt"
    if os.path.exists(dest):
        dest = "%s.corrupt-%s" % (PANEL_CONFIG,
                                  time.strftime("%Y%m%d-%H%M%S"))
        n = 1
        while os.path.exists(dest):
            n += 1
            dest = "%s.corrupt-%s-%d" % (PANEL_CONFIG,
                                         time.strftime("%Y%m%d-%H%M%S"), n)
    try:
        fd = os.open(dest, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(raw)
        os.chmod(dest, 0o600)
    except OSError as e:
        print("wgm-panel: WARNING could not preserve corrupt config "
              "to %s: %s" % (dest, e), file=sys.stderr, flush=True)
        return None
    return dest


def _invalidate_sessions_for_config_change(old, new):
    """External auth/path changes sign everyone out even if the CLI
    forgot to bump auth_epoch (epoch mismatch also covers it)."""
    if not old or not new:
        return
    if all(old.get(k) == new.get(k) for k in _AUTH_FIELDS):
        return
    sessions = globals().get("_sessions")
    lock = globals().get("_sessions_lock")
    if sessions is not None and lock is not None:
        with lock:
            sessions.clear()
    close_all = globals().get("close_all_terminals")
    if close_all is not None:
        try:
            close_all()
        except Exception:
            pass


def _new_code_cfg(old=None):
    fresh = "%08d" % secrets.randbelow(100_000_000)
    salt = secrets.token_hex(16)
    cfg = dict(old or {})
    # Preserve a valid secret_path across corrupt/legacy regeneration.
    if not _SECRET_PATH_RE.match(str(cfg.get("secret_path") or "")):
        cfg["secret_path"] = (secrets.token_urlsafe(12)
                              .replace("-", "").replace("_", ""))
    cfg.update({"salt": salt, "code_hash": _hash_code(salt, fresh),
                "code_plain": fresh,
                "auth_epoch": _bump_epoch(old) if old else 1})
    cfg.setdefault("port", 7788)
    cfg.setdefault("created", int(time.time()))
    for k in _LEGACY_AUTH_FIELDS:
        cfg.pop(k, None)
    return cfg, fresh


def _save_config(cfg):
    global _cfg, _cfg_stamp
    _atomic_write_bytes(PANEL_CONFIG,
                        (json.dumps(cfg, indent=2) + "\n").encode(), 0o600)
    _cfg = cfg
    _cfg_stamp = _config_stamp()


def _save_config_degrade(cfg, stamp):
    """Save, or keep serving the in-memory cfg instead of crashing."""
    global _cfg, _cfg_stamp
    try:
        _save_config(cfg)
        return True
    except OSError as e:
        print("wgm-panel: WARNING could not save panel config (%s); "
              "continuing with in-memory config" % type(e).__name__,
              file=sys.stderr, flush=True)
        _cfg = cfg
        _cfg_stamp = stamp
        return False


def load_config():
    """Load panel config; create it (secret path + login code) on first run.
    Returns (config, fresh_code_or_None). code_plain is kept in the
    chmod-600 config so the CLI can display it (user choice).

    The file is re-read whenever its content hash changes, so external
    CLI changes take effect without a restart; an auth-field change
    invalidates sessions and terminals. A corrupt file is preserved as
    .corrupt before regeneration (valid secret_path is preserved).
    Save failures degrade to in-memory config, never crash."""
    global _cfg, _cfg_stamp
    with _cfg_lock:
        stamp = _config_stamp()
        if _cfg is not None and stamp == _cfg_stamp:
            return _cfg, None
        if stamp is None and _cfg is not None:
            _cfg_stamp = None
            return _cfg, None
        cfg = None
        raw = None
        corrupt = False
        if stamp is not None:
            try:
                st = os.stat(PANEL_CONFIG)
                if st.st_mode & 0o077:
                    print("wgm-panel: WARNING panel config permissions "
                          "are too open; chmod 600", file=sys.stderr,
                          flush=True)
                    try:
                        os.chmod(PANEL_CONFIG, 0o600)
                    except OSError:
                        pass
                with open(PANEL_CONFIG, "rb") as f:
                    raw = f.read()
                cfg = json.loads(raw.decode("utf-8"))
            except (OSError, ValueError, UnicodeDecodeError):
                corrupt = True
            if not corrupt and not _config_valid(cfg):
                corrupt = True
        fresh = None
        old = _cfg
        if corrupt or not _config_valid(cfg):
            keep = cfg if isinstance(cfg, dict) else None
            if corrupt and raw is not None:
                kept = _preserve_corrupt_config(raw)
                print("wgm-panel: WARNING panel config is corrupt; "
                      "preserved as %s and regenerating a fresh login "
                      "code" % (kept or "(backup failed)"),
                      file=sys.stderr, flush=True)
                try:
                    _audit("config-corrupt-regenerated")
                except Exception:
                    pass
            cfg, fresh = _new_code_cfg(keep)
            _save_config_degrade(cfg, stamp)
            _invalidate_sessions_for_config_change(old, cfg)
            if old is not None:
                close_all = globals().get("close_all_terminals")
                if close_all is not None:
                    close_all()
            return cfg, fresh
        # Legacy custom-password/TOTP fields, or plain/hash mismatch:
        # strip, verify code_plain against the hash, re-mint on mismatch
        # (preserving secret_path), bump epoch.
        plain = cfg.get("code_plain")
        plain_ok = bool(plain) and hmac.compare_digest(
            _hash_code(cfg["salt"], plain).encode(),
            cfg["code_hash"].encode())
        if any(k in cfg for k in _LEGACY_AUTH_FIELDS) or not plain_ok:
            if plain_ok and not any(k in cfg for k in _LEGACY_AUTH_FIELDS):
                pass
            elif plain_ok:
                cfg = dict(cfg)
                for k in _LEGACY_AUTH_FIELDS:
                    cfg.pop(k, None)
                cfg["auth_epoch"] = _bump_epoch(cfg)
                _save_config_degrade(cfg, stamp)
                _invalidate_sessions_for_config_change(old, cfg)
                _audit("legacy-auth-fields-removed")
                return cfg, None
            else:
                cfg, fresh = _new_code_cfg(cfg)
                _save_config_degrade(cfg, stamp)
                _invalidate_sessions_for_config_change(old, cfg)
                _audit("login-code-reminted")
                return cfg, fresh
        _cfg = cfg
        _cfg_stamp = stamp
        _invalidate_sessions_for_config_change(old, cfg)
        return cfg, fresh


def update_config(**kw):
    with _cfg_lock, _config_flock():
        current, _ = load_config()
        cfg = dict(current or {})
        old = dict(cfg)
        cfg.update(kw)
        _save_config(cfg)
        _invalidate_sessions_for_config_change(old, cfg)
        return cfg


_audit_lock = threading.Lock()
AUDIT_MAX_BYTES = 1024 * 1024


def _audit(event, ip="-"):
    event = re.sub(r"[^A-Za-z0-9_.:-]", "-", str(event))[:80]
    ip = re.sub(r"[^A-Za-z0-9_.:-]", "-", str(ip or "-"))[:64]
    try:
        path = os.path.join(os.path.dirname(PANEL_CONFIG) or ".",
                            ".wgm-panel-audit.log")
        with _audit_lock:
            try:
                if os.path.getsize(path) > AUDIT_MAX_BYTES:
                    os.replace(path, path + ".1")
                    try:
                        os.chmod(path + ".1", 0o600)
                    except OSError:
                        pass
            except OSError:
                pass
            fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND
                         | getattr(os, "O_NOFOLLOW", 0), 0o600)
            try:
                os.write(fd, ("%s %s ip=%s\n" % (
                    time.strftime("%Y-%m-%dT%H:%M:%S"), event, ip)).encode())
                os.fsync(fd)
            finally:
                os.close(fd)
            try:
                os.chmod(path, 0o600)
            except OSError:
                pass
    except OSError:
        pass


def _epoch(cfg):
    try:
        return int((cfg or {}).get("auth_epoch", 1))
    except (TypeError, ValueError):
        return 1


def _bump_epoch(cfg):
    return _epoch(cfg) + 1


def check_code(code):
    cfg, _ = load_config()
    if not cfg or not isinstance(code, str):
        return False
    if not cfg.get("salt") or not cfg.get("code_hash"):
        return False
    return hmac.compare_digest(
        _hash_code(cfg["salt"], code.strip()).encode(),
        str(cfg["code_hash"]).encode())


def reset_code(ip="-"):
    """Atomic epoch bump under cfg lock + flock; kills sessions/terminals."""
    with _cfg_lock, _config_flock():
        cfg, _ = load_config()
        code = "%08d" % secrets.randbelow(100_000_000)
        salt = secrets.token_hex(16)
        new = dict(cfg)
        new.update(salt=salt, code_hash=_hash_code(salt, code),
                   code_plain=code, auth_epoch=_bump_epoch(cfg))
        _save_config(new)
        _invalidate_sessions_for_config_change(cfg, new)
    _audit("login-code-reset", ip)
    return code


def panel_scheme(cfg=None):
    cfg = cfg or load_config()[0]
    return "https" if cfg.get("tls_enabled") else "http"


def panel_url(port=None, host=None):
    cfg, _ = load_config()
    port = port or cfg.get("port", 7788)
    host = host or server_ip()
    if ":" in str(host) and not str(host).startswith("["):
        host = "[%s]" % host
    return "%s://%s:%s/%s/" % (panel_scheme(cfg), host, port,
                               cfg["secret_path"])


def tls_paths(cfg=None):
    cfg = cfg or load_config()[0]
    base = os.path.dirname(PANEL_CONFIG) or "."
    return (cfg.get("tls_cert") or os.path.join(base, ".wgm-panel-cert.pem"),
            cfg.get("tls_key") or os.path.join(base, ".wgm-panel-key.pem"))


def enable_tls():
    cfg, _ = load_config()
    cert, key = tls_paths(cfg)
    ip = server_ip()
    san = "IP:%s,DNS:localhost" % ip
    for existing in (cert, key):
        if os.path.exists(existing):
            bak = "%s.bak-%s" % (existing, time.strftime("%Y%m%d-%H%M%S"))
            try:
                shutil.copyfile(existing, bak)
                os.chmod(bak, 0o600)
            except OSError:
                pass
    rc, out = run(["openssl", "req", "-x509", "-newkey", "rsa:2048",
                   "-keyout", key, "-out", cert, "-days", "825", "-nodes",
                   "-subj", "/CN=%s" % ip, "-addext",
                   "subjectAltName=%s" % san], timeout=60)
    if rc != 0:
        # older openssl without -addext
        rc, out = run(["openssl", "req", "-x509", "-newkey", "rsa:2048",
                       "-keyout", key, "-out", cert, "-days", "825",
                       "-nodes", "-subj", "/CN=%s" % ip], timeout=60)
    if rc != 0:
        raise ValueError("openssl failed to generate a certificate")
    os.chmod(key, 0o600)
    os.chmod(cert, 0o644)
    update_config(tls_enabled=True, tls_cert=cert, tls_key=key)
    _audit("tls-enabled-self-signed")


def disable_tls():
    update_config(tls_enabled=False)
    _audit("tls-disabled")


def server_ip():
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("1.1.1.1", 53))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except OSError:
        return "127.0.0.1"


# ------------------------------------------------------------- shell utils --
_SAFE_ENV = {"PATH": "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:"
                      "/sbin:/bin",
             "LANG": "C.UTF-8", "LC_ALL": "C.UTF-8", "HOME": "/root"}


def run(cmd, timeout=15):
    """Run a command, return (rc, stdout+stderr capped). Never raises.
    Own process group (timeout kills the whole tree), safe PATH."""
    try:
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True,
                                env=dict(_SAFE_ENV), start_new_session=True)
    except OSError as e:
        return 1, type(e).__name__
    try:
        out, _ = proc.communicate(timeout=timeout)
        return proc.returncode, (out or "").strip()[-262144:]
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except OSError:
            pass
        try:
            out, _ = proc.communicate(timeout=5)
        except Exception:
            out = ""
        return 1, ((out or "").strip()[-65536:] + " (timed out)").strip()


def sys_mutate(cmd, timeout=30):
    """Mutating system command; skipped in WGM_SKIP_SYSTEM test mode."""
    if SKIP_SYSTEM:
        return 0, "(skipped: test mode)"
    return run(cmd, timeout)


# --------------------------------------------------------- config parsing ---
def get_field(path, field):
    """Same as Outbound's get_field: first case-insensitive 'Field = value'."""
    try:
        with open(path, errors="replace") as f:
            for line in f:
                m = re.match(r"\s*%s\s*=\s*(.*?)\s*$" % re.escape(field), line, re.I)
                if m:
                    return m.group(1).replace("\r", "")
    except OSError:
        pass
    return ""


def parse_conf_text(text):
    fields = {}
    for line in text.splitlines():
        m = re.match(r"\s*([A-Za-z]+)\s*=\s*(.*?)\s*$", line)
        if m and m.group(1).lower() not in fields:
            val = m.group(2).strip().strip('"').strip("'").strip()
            # tolerate trailing inline comments ("Key = abc… # note");
            # '#' never appears in base64 keys, hosts or addresses
            val = re.split(r"\s+#", val)[0].strip()
            fields[m.group(1).lower()] = val
    return fields


def get_mark(path):
    """Same as Outbound's get_mark."""
    try:
        text = open(path, errors="replace").read()
    except OSError:
        return None
    for pat in (r"fwmark (\d+)", r"^PostUp = ip route add .* table (\d+)", r"^Table = (\d+)"):
        m = re.search(pat, text, re.M)
        if m:
            return int(m.group(1))
    return None


def tunnel_has_v6(path):
    try:
        return "ip -6 route add ::/0 dev" in open(path, errors="replace").read()
    except OSError:
        return False


def v6_enabled():
    try:
        return os.path.exists("/proc/net/if_inet6") and \
            open("/proc/sys/net/ipv6/conf/all/disable_ipv6").read().strip() == "0"
    except OSError:
        return False


def conf_names():
    try:
        names = [f[:-5] for f in os.listdir(WG_DIR) if f.endswith(".conf")]
    except OSError:
        return []
    return sorted(n for n in names if n != "wgtest" and NAME_RE.match(n))


def find_free_table():
    """Same as Outbound's find_free_table: first free 1..250 mark/table."""
    used = set()
    _, out = run(["ip", "rule", "show"], timeout=5)
    used.update(int(x) for x in re.findall(r"lookup (\d+)", out))
    for n in conf_names():
        m = get_mark(os.path.join(WG_DIR, n + ".conf"))
        if m:
            used.add(m)
    for t in range(1, 251):
        if t not in used:
            return t
    return None


def key_in_use(privkey, skip=None):
    for n in conf_names():
        if n == skip:
            continue
        if get_field(os.path.join(WG_DIR, n + ".conf"), "PrivateKey") == privkey and privkey:
            return n
    return None


# --------------------------------------------------------------- country ----
_country_mem = {}
_country_lock = threading.Lock()


def _country_cached(ip):
    if ip in _country_mem:
        return _country_mem[ip]
    try:
        for line in open(IP_CACHE, errors="replace"):
            if line.startswith(ip + "="):
                cc = line.strip().split("=", 1)[1]
                if re.fullmatch(r"[A-Za-z]{2}", cc):
                    _country_mem[ip] = cc.upper()
                    return _country_mem[ip]
    except OSError:
        pass
    return None


_country_attempt = {}   # ip -> (next_retry_ts, fail_count)
_country_inflight = set()


def _is_global_ip(ip):
    try:
        return ipaddress.ip_address(ip).is_global
    except ValueError:
        return False


def country(ip):
    """Cached country code; background fill (ipinfo.io). Non-global IPs
    are skipped; failures retry with backoff (never cached as ??)."""
    if not ip or not _is_global_ip(ip):
        return "??"
    cc = _country_cached(ip)
    if cc:
        return cc
    with _country_lock:
        if ip in _country_inflight:
            return "??"
        retry_at, fails = _country_attempt.get(ip, (0, 0))
        if time.time() < retry_at:
            return "??"
        _country_inflight.add(ip)

    def fetch():
        try:
            req = urllib.request.Request(
                "https://ipinfo.io/%s/country" % ip,
                headers={"User-Agent": "wgm-panel"})
            with urllib.request.urlopen(req, timeout=3) as r:
                got = r.read(64).decode(errors="replace").strip()
            if re.fullmatch(r"[A-Za-z]{2}", got):
                with _country_lock:
                    _country_mem[ip] = got.upper()
                    _country_attempt.pop(ip, None)
                    try:
                        fd = os.open(IP_CACHE, os.O_WRONLY | os.O_CREAT
                                     | os.O_APPEND
                                     | getattr(os, "O_NOFOLLOW", 0), 0o600)
                        try:
                            os.write(fd, ("%s=%s\n" % (ip, got)).encode())
                        finally:
                            os.close(fd)
                    except OSError:
                        pass
                return
            raise ValueError("bad country reply")
        except Exception:
            with _country_lock:
                n = _country_attempt.get(ip, (0, 0))[1] + 1
                _country_attempt[ip] = (
                    time.time() + min(3600, 60 * (2 ** min(n, 6))), n)
        finally:
            with _country_lock:
                _country_inflight.discard(ip)
    threading.Thread(target=fetch, daemon=True).start()
    return "??"


def flag(cc):
    if cc and re.fullmatch(r"[A-Z]{2}", cc):
        if cc == "UK":
            cc = "GB"
        return "".join(chr(0x1F1E6 + ord(c) - 65) for c in cc)
    return "--"


_geo_mem = {}
_geo_attempt = {}
_geo_lock = threading.Lock()


def _geo_clean(raw):
    """Normalize an ipinfo.io reply (or seeded test value) for the UI."""
    if not isinstance(raw, dict):
        return None
    city = str(raw.get("city") or "").strip()
    cc = str(raw.get("country_code") or raw.get("country") or "").strip().upper()
    if not re.fullmatch(r"[A-Z]{2}", cc):
        cc = ""
    isp = str(raw.get("isp") or raw.get("org") or "").strip()
    isp = re.sub(r"^AS\d+\s+", "", isp)       # "AS24940 Hetzner…" -> name
    if not (city or cc or isp):
        return None
    return {"city": city or None, "country_code": cc or None,
            "isp": isp or None}


def _geo_from_file(ip):
    try:
        with open(GEO_CACHE) as f:
            return _geo_clean(json.load(f).get(ip))
    except (OSError, ValueError, AttributeError):
        return None


def _geo_save(ip, geo):
    with _geo_lock:
        try:
            try:
                with open(GEO_CACHE) as f:
                    data = json.load(f)
                if not isinstance(data, dict):
                    data = {}
            except (OSError, ValueError):
                data = {}
            data[ip] = geo
            _atomic_write_bytes(GEO_CACHE, json.dumps(data).encode(), 0o600)
        except OSError:
            pass


def _test_geo():
    """Seeded location/ISP for WGM_SKIP_SYSTEM tests: JSON file named by
    WGM_TEST_GEO. Never used in production."""
    path = os.environ.get("WGM_TEST_GEO")
    if not (SKIP_SYSTEM and path):
        return None
    try:
        with open(path) as f:
            return _geo_clean(json.load(f))
    except (OSError, ValueError):
        return None


def server_geo(ip=None):
    """City / country / ISP for the server's public IP (Overview card).

    Same ipinfo.io source and background-fill pattern as country():
    status replies never block on the network, the result is cached in
    memory and in .ip-info-cache next to the country cache, and any
    failure just leaves the fields empty (UI shows "—")."""
    seeded = _test_geo()
    if seeded is not None:
        return seeded
    ip = ip or server_ip()
    empty = {"city": None, "country_code": None, "isp": None}
    try:
        if not ipaddress.ip_address(ip).is_global:
            return empty
    except ValueError:
        return empty
    with _geo_lock:
        if ip in _geo_mem:
            return _geo_mem[ip]
        cached = _geo_from_file(ip)
        if cached:
            _geo_mem[ip] = cached
            return cached
        _att = _geo_attempt.get(ip, (0, 0))
        if time.time() < _att[0]:
            return empty                # backing off after failures
        _geo_attempt[ip] = (time.time() + 600, _att[1])

        def fetch():
            try:
                req = urllib.request.Request(
                    "https://ipinfo.io/%s/json" % ip,
                    headers={"User-Agent": "wgm-panel"})
                with urllib.request.urlopen(req, timeout=4) as r:
                    geo = _geo_clean(json.loads(r.read(8192).decode(errors="replace")))
                if geo:
                    with _geo_lock:
                        _geo_mem[ip] = geo
                        _geo_attempt.pop(ip, None)
                    _geo_save(ip, geo)
                    cc = geo.get("country_code")
                    if cc and _country_cached(ip) != cc:
                        _country_mem[ip] = cc
                        try:
                            with open(IP_CACHE, "a") as f:
                                f.write("%s=%s\n" % (ip, cc))
                        except OSError:
                            pass
            except Exception:
                with _geo_lock:
                    n = _geo_attempt.get(ip, (0, 0))[1] + 1
                    _geo_attempt[ip] = (
                        time.time() + min(3600, 300 * (2 ** min(n, 4))), n)
        threading.Thread(target=fetch, daemon=True).start()
    return empty


# ------------------------------------------------------------ system info ---
_prev_cpu = [None]
_prev_net = [None]
_prev_transfer = {}


def cpu_percent():
    try:
        parts = [int(x) for x in open("/proc/stat").readline().split()[1:9]]
    except (OSError, ValueError):
        return 0
    total, idle = sum(parts), parts[3] + parts[4]
    prev, _prev_cpu[0] = _prev_cpu[0], (total, idle)
    if not prev or total == prev[0]:
        return 0
    return max(0, min(100, round(100 * (1 - (idle - prev[1]) / (total - prev[0])))))


def mem_info():
    info = {}
    try:
        for line in open("/proc/meminfo"):
            k, _, v = line.partition(":")
            info[k] = int(v.split()[0]) * 1024
    except (OSError, ValueError, IndexError):
        pass
    total = info.get("MemTotal", 0)
    avail = info.get("MemAvailable", info.get("MemFree", 0))
    used = max(0, total - avail)
    swap_total = info.get("SwapTotal", 0)
    swap_used = max(0, swap_total - info.get("SwapFree", 0))
    return {"used": used, "total": total,
            "percent": round(100 * used / total) if total else 0,
            "swap_used": swap_used, "swap_total": swap_total,
            "swap_percent": round(100 * swap_used / swap_total) if swap_total else 0}


def net_rates():
    """Whole-machine RX/TX bytes/sec from /proc/net/dev (non-loopback)."""
    rx = tx = 0
    try:
        for line in open("/proc/net/dev").readlines()[2:]:
            name, _, rest = line.partition(":")
            if name.strip() == "lo":
                continue
            f = rest.split()
            rx += int(f[0]); tx += int(f[8])
    except (OSError, ValueError, IndexError):
        pass
    now = time.time()
    prev, _prev_net[0] = _prev_net[0], (now, rx, tx)
    if not prev or now - prev[0] < 0.2:
        return 0, 0
    dt = now - prev[0]
    return max(0, int((rx - prev[1]) / dt)), max(0, int((tx - prev[2]) / dt))


def sysctl(name):
    try:
        return open("/proc/sys/" + name.replace(".", "/")).read().strip()
    except OSError:
        return "?"


def system_info():
    rxr, txr = net_rates()
    try:
        disk = shutil.disk_usage("/")
        disk_d = {"used": disk.used, "total": disk.total,
                  "percent": round(100 * disk.used / disk.total) if disk.total else 0}
    except OSError:
        disk_d = {"used": 0, "total": 0, "percent": 0}
    try:
        _la = open("/proc/loadavg").read().split()
        load = float(_la[0])
        load_avg = [float(_la[0]), float(_la[1]), float(_la[2])]
    except (OSError, ValueError, IndexError):
        load = 0.0
        load_avg = [0.0, 0.0, 0.0]
    os_name = "Linux"
    try:
        for _line in open("/etc/os-release"):
            if _line.startswith("PRETTY_NAME="):
                os_name = _line.split("=", 1)[1].strip().strip('"') or os_name
                break
    except OSError:
        pass
    try:
        uptime = int(float(open("/proc/uptime").read().split()[0]))
    except (OSError, ValueError, IndexError):
        uptime = 0
    _, wgv = run(["wg", "--version"], timeout=5)
    m = re.search(r"v?(\d+\.\d+\.\d+)", wgv)
    # BackPack shows a short OS ("Ubuntu 22.04"), not the full PRETTY_NAME
    # plus kernel: keep name + major.minor, drop point release and "LTS".
    os_short = re.sub(r"(\d+\.\d+)\.\d+", r"\1", os_name)
    os_short = re.sub(r"\s+LTS\b", "", os_short).strip()
    ip = server_ip()
    geo = server_geo(ip)
    return {
        "hostname": socket.gethostname(),
        "server_ip": ip,
        "location_city": geo.get("city"),
        "location_country": geo.get("country_code"),
        "isp": geo.get("isp"),
        "cpu": cpu_percent(),
        "ram": mem_info(),
        "disk": disk_d,
        "load": load,
        "load_avg": load_avg,
        "cores": os.cpu_count() or 1,
        "os": os_name,
        "os_short": os_short,
        "wgm_version": "Outbound 2.0.0",
        "uptime": uptime,
        "rx_rate": rxr, "tx_rate": txr,
        "kernel": os.uname().release if hasattr(os, "uname") else "?",
        "congestion": sysctl("net.ipv4.tcp_congestion_control"),
        "qdisc": sysctl("net.core.default_qdisc"),
        "ip_forward": sysctl("net.ipv4.ip_forward"),
        "ipv6": v6_enabled(),
        "wg_version": m.group(1) if m else "not installed",
        "panel_version": VERSION,
        "time": int(time.time()),
    }


# ---------------------------------------------------------------- tunnels ---
_ping_lock = threading.Lock()
_ping_results = {}          # name -> {ms, loss, ts} from auto/manual ping
_ping_started = False


def _test_ping(name):
    """Seeded ping for WGM_SKIP_SYSTEM tests: JSON file named by
    WGM_TEST_PINGS, {tunnel: ms} or {tunnel: {ms, loss}}. Never in prod."""
    path = os.environ.get("WGM_TEST_PINGS")
    if not (SKIP_SYSTEM and path):
        return None
    try:
        with open(path) as f:
            v = json.load(f).get(name)
        if v is None:
            return None
        if isinstance(v, dict):
            return {"ms": v.get("ms"), "loss": v.get("loss", 0.0),
                    "ts": int(time.time())}
        return {"ms": float(v), "loss": 0.0, "ts": int(time.time())}
    except (OSError, ValueError, TypeError, AttributeError):
        return None


PING_STALE_SECONDS = 90     # ~3 auto-ping intervals; older = unknown


def ping_fields(name):
    """Last known ping for status API: {ping_ms, ping_loss, ping_ts}.
    Results older than ~90s expire to unknown so a stale success (or a
    stale 100% loss) never drives the state forever."""
    seeded = _test_ping(name)
    if seeded is not None:
        r = seeded
    else:
        with _ping_lock:
            r = _ping_results.get(name)
    if not r:
        return {"ping_ms": None, "ping_loss": None, "ping_ts": None}
    ts = r.get("ts")
    stale_after = max(PING_STALE_SECONDS,
                      PING_INTERVAL * 3 if PING_INTERVAL else 0)
    if ts is None or time.time() - ts > stale_after:
        return {"ping_ms": None, "ping_loss": None, "ping_ts": None}
    return {"ping_ms": r.get("ms"), "ping_loss": r.get("loss"),
            "ping_ts": ts}


STATE_LABELS = {"online": "Online", "degraded": "Degraded",
                "no_reply": "No reply", "offline": "Offline",
                "checking": "Checking\u2026"}


def tunnel_state(up, handshake_age, ping_ms, ping_loss, ping_known):
    """Computed health state; interface-up alone is NOT Online.

    online    up + ping replies with loss < 20% + fresh handshake
    degraded  up + loss 20-99%, or handshake stale 120-180s
    no_reply  up + ping 100% loss / no reply, or handshake >180s/never
    offline   interface down
    checking  up, handshake fresh, no ping result yet
    """
    if not up:
        return "offline"
    if ping_known and (ping_ms is None or (ping_loss or 0) >= 100):
        return "no_reply"
    if handshake_age is None or handshake_age > 180:
        return "no_reply"
    if ping_known and (ping_loss or 0) >= 20:
        return "degraded"
    if handshake_age >= 120:
        return "degraded"
    if not ping_known:
        return "checking"
    return "online"


def record_ping(name, result):
    with _ping_lock:
        _ping_results[name] = {"ms": result.get("avg_ms"),
                               "loss": result.get("loss_percent"),
                               "ts": int(time.time())}

def iface_up(name):
    if SKIP_SYSTEM:
        return False
    rc, _ = run(["ip", "link", "show", name], timeout=5)
    return rc == 0


def wg_stats(name):
    """(handshake_ts, rx_bytes, tx_bytes) summed over ALL peers."""
    hs = rx = tx = 0
    rc, out = run(["wg", "show", name, "latest-handshakes"], timeout=5)
    if rc == 0 and out:
        for line in out.splitlines():
            parts = line.split()
            if len(parts) >= 2:
                try:
                    hs = max(hs, int(parts[1]))
                except ValueError:
                    pass
    rc, out = run(["wg", "show", name, "transfer"], timeout=5)
    if rc == 0 and out:
        for line in out.splitlines():
            parts = line.split()
            if len(parts) >= 3:
                try:
                    rx += int(parts[1]); tx += int(parts[2])
                except ValueError:
                    pass
    return hs, rx, tx


def tunnel_info(name):
    path = os.path.join(WG_DIR, name + ".conf")
    endpoint = get_field(path, "Endpoint")
    ep_ip = endpoint.rsplit(":", 1)[0] if ":" in endpoint else endpoint
    cc = country(ep_ip)
    up = iface_up(name)
    hs, rx, tx = wg_stats(name) if up else (0, 0, 0)
    now = time.time()
    rx_rate = tx_rate = 0
    prev = _prev_transfer.get(name)
    if up and prev and now - prev[0] >= 0.2:
        dt = now - prev[0]
        rx_rate = max(0, int((rx - prev[1]) / dt))
        tx_rate = max(0, int((tx - prev[2]) / dt))
    if up:
        _prev_transfer[name] = (now, rx, tx)
    rc, enabled = run(["systemctl", "is-enabled", "wg-quick@" + name], timeout=5)
    pf = ping_fields(name)
    hs_age = max(0, int(now) - hs) if hs else None
    state = tunnel_state(up, hs_age, pf["ping_ms"], pf["ping_loss"],
                         pf["ping_ts"] is not None)
    return {
        "name": name,
        "endpoint": endpoint,
        "endpoint_ip": ep_ip,
        "country": cc,
        "flag": flag(cc),
        "address": get_field(path, "Address"),
        "up": up,
        "enabled": enabled.strip() == "enabled",
        "handshake_ts": hs,
        "handshake_age": hs_age,
        "state": state, "state_label": STATE_LABELS[state],
        "rx": rx, "tx": tx, "rx_rate": rx_rate, "tx_rate": tx_rate,
        **pf,
        "history_first_sample": history_first_samples().get(name),
        "mark": get_mark(path),
        "ipv6": tunnel_has_v6(path),
        "public_key": get_field(path, "PublicKey"),
        # PrivateKey / PresharedKey are deliberately never included.
    }


# --------------------------------------------------------- chart history --
_history_lock = threading.Lock()
_sampler_started = False
_first_sample_cache = {"ts": 0, "data": {}}


def history_first_samples(now=None):
    """{tunnel: first sample ts} for chart-window availability (7d/30d
    stay grayed out until history actually spans past 24h / 7d).
    Cached ~55s: status polls every 2s. Never raises."""
    explicit = now is not None
    now = int(now or time.time())
    if (not explicit and _first_sample_cache["ts"]
            and now - _first_sample_cache["ts"] < 55):
        return _first_sample_cache["data"]
    data = {}
    try:
        with _history_lock:
            conn = _history_conn()
            try:
                data = {name: ts for name, ts in conn.execute(
                    "SELECT tunnel, MIN(ts) FROM samples GROUP BY tunnel")}
            finally:
                conn.close()
    except Exception as e:                      # log + continue
        print("wgm-panel: history span failed: %s" % e, flush=True)
    if not explicit:
        _first_sample_cache.update(ts=now, data=data)
    return data


def history_span(now=None):
    """Global history span for the status payload."""
    now = int(now or time.time())
    firsts = [ts for ts in history_first_samples(now).values() if ts]
    first = min(firsts) if firsts else None
    return {"first_sample": first,
            "span_seconds": max(0, now - first) if first else 0}


def _history_conn():
    parent = os.path.dirname(HISTORY_DB)
    if parent:
        os.makedirs(parent, exist_ok=True)
    for attempt in (0, 1):
        conn = sqlite3.connect(HISTORY_DB, timeout=10)
        try:
            conn.execute("PRAGMA journal_mode=WAL")
            conn.execute("CREATE TABLE IF NOT EXISTS samples ("
                         "ts INTEGER NOT NULL, tunnel TEXT NOT NULL, "
                         "rx INTEGER NOT NULL, tx INTEGER NOT NULL, "
                         "up INTEGER)")
            cols = [r[1] for r in conn.execute("PRAGMA table_info(samples)")]
            if "up" not in cols:
                conn.execute("ALTER TABLE samples ADD COLUMN up INTEGER")
            conn.execute(
                "DELETE FROM samples WHERE rowid NOT IN "
                "(SELECT MAX(rowid) FROM samples GROUP BY ts, tunnel)")
            conn.execute("CREATE UNIQUE INDEX IF NOT EXISTS "
                         "samples_ts_tunnel ON samples (ts, tunnel)")
            conn.execute("CREATE INDEX IF NOT EXISTS samples_tunnel_ts "
                         "ON samples (tunnel, ts)")
            conn.commit()
            try:
                os.chmod(HISTORY_DB, 0o600)
            except OSError:
                pass
            return conn
        except sqlite3.DatabaseError:
            conn.close()
            if attempt:
                raise
            # Corrupt DB: quarantine (+wal/shm) and recreate fresh.
            stamp = time.strftime("%Y%m%d-%H%M%S")
            for suffix in ("", "-wal", "-shm"):
                try:
                    os.replace(HISTORY_DB + suffix,
                               "%s.corrupt-%s%s" % (HISTORY_DB, stamp, suffix))
                except OSError:
                    pass
            print("wgm-panel: WARNING history DB corrupt; quarantined "
                  "and recreated", file=sys.stderr, flush=True)
            _audit("history-db-quarantined")
        except Exception:
            conn.close()
            raise


def _test_counters(name):
    """Fake counters for WGM_SKIP_SYSTEM tests: JSON file named by
    WGM_TEST_COUNTERS, {tunnel: [rx, tx]}. Never used in production."""
    path = os.environ.get("WGM_TEST_COUNTERS")
    if not (SKIP_SYSTEM and path):
        return None
    try:
        with open(path) as f:
            vals = json.load(f).get(name)
        return int(vals[0]), int(vals[1])
    except (OSError, ValueError, TypeError, IndexError, AttributeError):
        return None


def record_history_sample(now=None):
    """Record one rx/tx counter + up-state sample per tunnel; prune
    >31 days. Up = computed state Online or Degraded (a dead peer with
    100% ping loss does not count toward uptime).
    Down tunnels carry their last counters forward (recording 0 would
    fake a counter reset and inflate totals when they return).
    Returns rows written. Never raises — a broken history DB must not
    break the panel."""
    now = int(now or time.time())
    rows = []
    for name in conf_names():
        fake = _test_counters(name)
        if fake is not None:
            rows.append((now, name, fake[0], fake[1], 1))
        elif iface_up(name):
            hs, rx, tx = wg_stats(name)
            pf = ping_fields(name)
            st = tunnel_state(True, max(0, now - hs) if hs else None,
                              pf["ping_ms"], pf["ping_loss"],
                              pf["ping_ts"] is not None)
            rows.append((now, name, rx, tx,
                         1 if st in ("online", "degraded") else 0))
        else:
            rows.append((now, name, None, None, 0))
    try:
        with _history_lock:
            conn = _history_conn()
            try:
                filled = []
                for ts, name, rx, tx, up in rows:
                    if rx is None:
                        last = conn.execute(
                            "SELECT rx, tx FROM samples WHERE tunnel = ? "
                            "ORDER BY ts DESC LIMIT 1", (name,)).fetchone()
                        rx, tx = last if last else (0, 0)
                    filled.append((ts, name, rx, tx, up))
                conn.executemany(
                    "INSERT INTO samples (ts, tunnel, rx, tx, up) "
                    "VALUES (?, ?, ?, ?, ?) ON CONFLICT(ts, tunnel) "
                    "DO UPDATE SET rx=excluded.rx, tx=excluded.tx, "
                    "up=excluded.up", filled)
                conn.execute("DELETE FROM samples WHERE ts < ?",
                             (now - HISTORY_RETENTION,))
                conn.commit()
            finally:
                conn.close()
    except Exception as e:                      # log + continue
        print("wgm-panel: history sample failed: %s" % e, flush=True)
        return 0
    return len(rows)


def _sampler_loop():
    nxt = time.time()
    while True:
        try:
            record_history_sample()
        except Exception as e:
            print("wgm-panel: sampler failed: %s" % type(e).__name__,
                  flush=True)
        nxt += HISTORY_INTERVAL
        delay = nxt - time.time()
        if delay < 0:
            nxt = time.time()
            delay = HISTORY_INTERVAL
        time.sleep(delay)


def start_history_sampler():
    global _sampler_started
    if _sampler_started:
        return
    _sampler_started = True
    threading.Thread(target=_sampler_loop, daemon=True,
                     name="wgm-history").start()


def tunnel_history(name, window, now=None):
    """Downsampled rx/tx rates + totals for one tunnel and window.
    Counter resets (tunnel restart) count the post-reset counter as the
    delta. Segments are prorated across the window edge and buckets."""
    secs = HISTORY_WINDOWS[window]
    now = int(now or time.time())
    start = now - secs
    if window == "live":
        # The browser already polls live rates every 2s; tell it to use
        # that series instead of the 60s sampler's.
        return {"name": name, "window": window, "live": True, "points": [],
                "totals": None, "samples": 0, "from": start, "to": now,
                "window_from": start, "domain_from": start,
                "first_sample": None, "coverage": 1.0, "zoomed": False,
                "collecting": False}
    with _history_lock:
        conn = _history_conn()
        try:
            rows = conn.execute(
                "SELECT ts, rx, tx FROM samples WHERE tunnel = ? "
                "AND ts >= ? AND ts <= ? ORDER BY ts",
                (name, start - HISTORY_INTERVAL * 2, now)).fetchall()
            base = conn.execute(
                "SELECT ts, rx, tx FROM samples WHERE tunnel = ? "
                "AND ts < ? ORDER BY ts DESC LIMIT 1",
                (name, start - HISTORY_INTERVAL * 2)).fetchone()
            first_row = conn.execute(
                "SELECT MIN(ts) FROM samples WHERE tunnel = ?",
                (name,)).fetchone()
        finally:
            conn.close()
    samples = ([base] if base else []) + rows
    in_window = [r for r in rows if r[0] >= start]
    first_sample = first_row[0] if first_row else None
    # Coverage: how much of the window actually has samples. History
    # collection may have started long after the window began (e.g.
    # today, window = 30 days) — bucketing over the full window then
    # gives a flat line + a vertical spike at the right edge. When
    # coverage is low, zoom the chart domain to the data that exists
    # (totals below still cover the full window honestly).
    if first_sample is None or first_sample <= start:
        coverage = 1.0
    else:
        coverage = max(0.0, min(1.0, (now - first_sample) / secs))
    zoomed = (len(in_window) >= 2 and first_sample is not None
              and first_sample > start and coverage < 0.25)
    if zoomed:
        pad = max(HISTORY_INTERVAL, int((now - first_sample) * 0.05))
        domain_from = max(start, first_sample - pad)
    else:
        domain_from = start
    domain_secs = max(1, now - domain_from)
    n_buckets = 90
    width = domain_secs / n_buckets
    buckets = [[0.0, 0.0] for _ in range(n_buckets)]
    tot_rx = tot_tx = 0.0
    for (t0, rx0, tx0), (t1, rx1, tx1) in zip(samples, samples[1:]):
        if t1 <= start or t1 <= t0:
            continue
        raw_rx = rx1 - rx0 if rx1 >= rx0 else rx1   # counter reset
        raw_tx = tx1 - tx0 if tx1 >= tx0 else tx1
        lo = max(t0, start)
        frac = (t1 - lo) / (t1 - t0)
        tot_rx += raw_rx * frac
        tot_tx += raw_tx * frac
        # Spread the segment over the chart-domain buckets it overlaps
        # as an average rate (bytes / bucket width below) — never a
        # bucket max, and a long gap must not spike into one bucket.
        hi = min(t1, now)
        lo_b = max(t0, domain_from)
        if hi <= lo_b:
            continue
        frac_b = (hi - lo_b) / (t1 - t0)
        drx, dtx = raw_rx * frac_b, raw_tx * frac_b
        i0 = min(n_buckets - 1, int((lo_b - domain_from) / width))
        i1 = min(n_buckets - 1, int((hi - domain_from) / width))
        span = max(1, hi - lo_b)
        for i in range(i0, i1 + 1):
            b_lo = domain_from + i * width
            overlap = min(hi, b_lo + width) - max(lo_b, b_lo)
            if overlap > 0:
                buckets[i][0] += drx * overlap / span
                buckets[i][1] += dtx * overlap / span
    collecting = len(in_window) < 2
    points = [] if collecting else [
        {"ts": int(domain_from + i * width),
         "rx_rate": round(b[0] / width, 2),
         "tx_rate": round(b[1] / width, 2)}
        for i, b in enumerate(buckets)]
    return {"name": name, "window": window, "live": False,
            "points": points,
            "totals": {"rx": int(tot_rx), "tx": int(tot_tx)},
            "samples": len(in_window),
            "from": domain_from, "to": now,
            "window_from": start, "domain_from": domain_from,
            "first_sample": first_sample,
            "span_seconds": max(0, now - first_sample)
            if first_sample else 0,
            "coverage": round(coverage, 4), "zoomed": zoomed,
            "collecting": collecting}


def _history_rows(name, start, now):
    """Samples in [start, now] plus one base sample before start."""
    with _history_lock:
        conn = _history_conn()
        try:
            rows = conn.execute(
                "SELECT ts, rx, tx, up FROM samples WHERE tunnel = ? "
                "AND ts >= ? AND ts <= ? ORDER BY ts",
                (name, start, now)).fetchall()
            base = conn.execute(
                "SELECT ts, rx, tx, up FROM samples WHERE tunnel = ? "
                "AND ts < ? ORDER BY ts DESC LIMIT 1",
                (name, start)).fetchone()
        finally:
            conn.close()
    return ([base] if base else []) + rows


def _segments(samples):
    """(t0, t1, drx, dtx) counter-delta segments, resets handled."""
    out = []
    for (t0, rx0, tx0, _u0), (t1, rx1, tx1, _u1) in zip(samples,
                                                         samples[1:]):
        if t1 <= t0:
            continue
        drx = rx1 - rx0 if rx1 >= rx0 else rx1
        dtx = tx1 - tx0 if tx1 >= tx0 else tx1
        out.append((t0, t1, float(drx), float(dtx)))
    return out


def _overlap_totals(segments, lo, hi):
    rx = tx = 0.0
    for t0, t1, drx, dtx in segments:
        a, b = max(t0, lo), min(t1, hi)
        if b > a:
            frac = (b - a) / (t1 - t0)
            rx += drx * frac
            tx += dtx * frac
    return rx, tx


def _uptime_pct(samples, lo, hi):
    """% of up-state samples in window, or None while collecting.
    Old rows (up NULL, before uptime tracking) are excluded."""
    vals = [r[3] for r in samples if lo <= r[0] <= hi and r[3] is not None]
    if not vals:
        return None, 0
    return round(100.0 * sum(vals) / len(vals), 1), len(vals)


def config_history(name):
    """Replace .bak backups for this tunnel, newest first."""
    prefix = name + ".conf."
    out = []
    try:
        files = os.listdir(WG_DIR)
    except OSError:
        files = []
    for f in files:
        if f.startswith(prefix) and f.endswith(".bak"):
            p = os.path.join(WG_DIR, f)
            try:
                st = os.stat(p)
            except OSError:
                continue
            out.append({"file": f, "ts": int(st.st_mtime),
                        "size": st.st_size})
    return sorted(out, key=lambda x: -x["ts"])


def tunnel_metrics(name, now=None):
    """Aggregates for the tunnel details modal: peak, uptime, per-day
    totals, last-24h series, peer fields, config history. No keys."""
    now = int(now or time.time())
    path = os.path.join(WG_DIR, name + ".conf")
    info = tunnel_info(name)
    week_start = now - 7 * 86400
    samples = _history_rows(name, week_start, now)
    segments = _segments(samples)
    day_start = now - 86400
    peak = None
    for t0, t1, drx, dtx in segments:
        if t1 <= day_start:
            continue
        rate = (drx + dtx) * 8 / (t1 - t0) / 1e6   # Mb/s carrying
        peak = rate if peak is None else max(peak, rate)
    up24, n24 = _uptime_pct(samples, day_start, now)
    up7, n7 = _uptime_pct(samples, week_start, now)
    # per calendar day (local), last 7 days incl. today
    lt = time.localtime(now)
    today0 = int(time.mktime((lt.tm_year, lt.tm_mon, lt.tm_mday,
                              0, 0, 0, 0, 0, -1)))
    per_day = []
    for i in range(6, -1, -1):
        lo = today0 - i * 86400
        hi = min(lo + 86400, now)
        rx, tx = _overlap_totals(segments, lo, hi)
        has = (any(lo <= r[0] < lo + 86400 for r in samples)
               or any(t0 < hi and t1 > lo for t0, t1, _a, _b in segments))
        per_day.append({"day_start": lo, "rx": int(rx), "tx": int(tx),
                        "has": bool(has)})
    # current up streak from samples (interface uptime estimate)
    streak = None
    if info["up"]:
        expect = now
        for ts, _rx, _tx, up in reversed(samples):
            if up != 1 or expect - ts > HISTORY_INTERVAL * 2.5 + 5:
                break
            streak = ts
            expect = ts
    keepalive = get_field(path, "PersistentKeepalive")
    return {
        "name": name, "tunnel": info,
        "allowed_ips": get_field(path, "AllowedIPs"),
        "keepalive": int(keepalive) if keepalive.isdigit() else None,
        "peak_day_mbps": round(peak, 2) if peak is not None else None,
        "uptime_24h": up24, "uptime_7d": up7,
        "uptime_samples_24h": n24, "uptime_samples_7d": n7,
        "up_since": streak,
        "per_day": per_day,
        "last24": tunnel_history(name, "24h", now),
        "config_history": config_history(name),
        "generated_ts": now,
    }


_overview_cache = {"ts": 0, "data": None}


def _local_midnight(ts):
    lt = time.localtime(ts)
    return int(time.mktime((lt.tm_year, lt.tm_mon, lt.tm_mday,
                            0, 0, 0, 0, 0, -1)))


def overview_daily(now=None):
    """All-tunnel traffic per calendar day, last 7 days (Overview card's
    wide daily bars, like BackPack). Only days since history collection
    actually started are returned — no invented zero days before that.
    Cached ~55s: status is polled every 2s and this scans a week of
    samples. Never raises; a broken DB just shows "collecting"."""
    explicit = now is not None
    now = int(now or time.time())
    if (not explicit and _overview_cache["data"] is not None
            and now - _overview_cache["ts"] < 55):
        return _overview_cache["data"]
    result = {"daily": [], "collecting": True}
    try:
        names = conf_names()
        today0 = _local_midnight(now)
        week0 = today0 - 6 * 86400
        first = None
        per_tunnel = []
        for name in names:
            samples = _history_rows(name, week0, now)
            per_tunnel.append(_segments(samples))
            in_range = [r[0] for r in samples if week0 <= r[0] <= now]
            if in_range:
                first = in_range[0] if first is None else min(first,
                                                              in_range[0])
        if first is not None:
            begin = max(week0, _local_midnight(first))
            daily = []
            lo = begin
            while lo <= today0:
                hi = min(lo + 86400, now)
                rx = tx = 0.0
                for segments in per_tunnel:
                    a, b = _overlap_totals(segments, lo, hi)
                    rx += a
                    tx += b
                daily.append({"day_start": lo, "rx": int(rx),
                              "tx": int(tx), "total": int(rx + tx)})
                lo += 86400
            result = {"daily": daily, "collecting": False}
    except Exception as e:                      # log + continue
        print("wgm-panel: overview daily failed: %s" % e, flush=True)
    if not explicit:
        _overview_cache.update(ts=now, data=result)
    return result


def link_test(name):
    """~10s latency/jitter/loss test: 20 pings through the tunnel."""
    r = ping_tunnel(name, count=20, interval=0.5)
    samples = r.get("samples") or []
    if SKIP_SYSTEM and not samples and r.get("avg_ms") is not None:
        samples = [r["avg_ms"]] * 20        # seeded test mode only
    jitter = None
    if len(samples) >= 2:
        jitter = round(sum(abs(b - a) for a, b in
                           zip(samples, samples[1:])) / (len(samples) - 1), 1)
    avg, loss = r.get("avg_ms"), r.get("loss_percent")
    if avg is None or (loss or 0) >= 20:
        verdict = ("Lossy link — check the endpoint server, UDP port / "
                   "firewall, and that the config keys still match.")
    elif (loss or 0) > 0 or avg > 150:
        verdict = ("High latency or some loss — usable, but expect slow "
                   "starts; a nearer endpoint would help.")
    elif avg <= 80:
        verdict = "Good link — low latency, no loss."
    else:
        verdict = "OK link — moderate latency, no loss."
    return {"name": name, "target": r.get("target"), "count": 20,
            "received": len(samples), "avg_ms": avg,
            "min_ms": r.get("min_ms"), "max_ms": r.get("max_ms"),
            "jitter_ms": jitter, "loss_percent": loss,
            "verdict": verdict}


def xray_outbound(name):
    """Same shape as Outbound's xray_outbound."""
    path = os.path.join(WG_DIR, name + ".conf")
    mark = get_mark(path) or 1
    return {
        "tag": name,
        "protocol": "freedom",
        "settings": {"domainStrategy": "UseIP" if tunnel_has_v6(path) else "UseIPv4"},
        "streamSettings": {"sockopt": {"mark": mark}},
    }


def ensure_failclosed(mark, conf_path):
    """Same as Outbound: marked traffic is dropped while the tunnel is down."""
    if not mark:
        return
    sys_mutate(["ip", "route", "replace", "blackhole", "0.0.0.0/0",
                "metric", "4000", "table", str(mark)])
    rc, out = run(["ip", "rule", "show"], timeout=5)
    if not re.search(r"lookup %d( |$)" % mark, out):
        sys_mutate(["ip", "rule", "add", "fwmark", str(mark), "table", str(mark)])
    try:
        conf_text = open(conf_path, errors="replace").read()
    except OSError:
        conf_text = ""
    if "ip -6 rule add" in conf_text:
        sys_mutate(["ip", "-6", "route", "replace", "blackhole", "::/0",
                    "metric", "4000", "table", str(mark)])
        rc, out = run(["ip", "-6", "rule", "show"], timeout=5)
        if not re.search(r"lookup %d( |$)" % mark, out):
            sys_mutate(["ip", "-6", "rule", "add", "fwmark", str(mark), "table", str(mark)])


def clear_mark_rules(mark):
    if not mark:
        return
    for fam in ([], ["-6"]):
        for _ in range(20):
            rc, _o = sys_mutate(["ip"] + fam + ["rule", "del", "fwmark", str(mark),
                                                "table", str(mark)])
            if rc != 0:
                break
        sys_mutate(["ip"] + fam + ["route", "flush", "table", str(mark)])


def _wg_down(name):
    if SKIP_SYSTEM:
        return True, ""
    rc, out = sys_mutate(["wg-quick", "down", name])
    if rc != 0 and iface_up(name):
        tail = "\n".join(l for l in out.splitlines()
                         if not l.startswith("[#]"))[-300:]
        return False, tail or "wg-quick down failed"
    return True, ""


def bring_up(name):
    """Same as Outbound's bring_up (minus its legacy-route repair)."""
    if iface_up(name):
        ok, msg = _wg_down(name)
        if not ok:
            return False, msg
    rc, out = sys_mutate(["wg-quick", "up", name])
    if rc != 0:
        tail = "\n".join(l for l in out.splitlines() if not l.startswith("[#]"))[-500:]
        return False, tail or "wg-quick up failed"
    rc, _out = sys_mutate(["systemctl", "enable", "wg-quick@" + name])
    if rc != 0 and not SKIP_SYSTEM:
        return True, ("up, but enabling at boot failed "
                      "(wg-quick@%s)" % name)
    return True, "up and enabled at boot (wg-quick@%s)" % name


def toggle_tunnel(name):
    with _mutation_lock:
        path = os.path.join(WG_DIR, name + ".conf")
        mark = get_mark(path)
        if iface_up(name):
            ok, msg = _wg_down(name)
            if not ok:
                return False, msg
            rc, _o = sys_mutate(["systemctl", "disable", "wg-quick@" + name])
            ensure_failclosed(mark, path)
            extra = "" if rc == 0 or SKIP_SYSTEM else \
                " (disabling at boot failed)"
            return True, ("%s is DOWN. Fail-closed: traffic marked %s is "
                          "dropped, not sent out directly.%s"
                          % (name, mark, extra))
        ok, msg = bring_up(name)
        return ok, ("%s is UP — %s" % (name, msg)) if ok else msg


def _reping_soon(name, delay=2.0):
    def _run():
        time.sleep(delay)
        try:
            if iface_up(name):
                ping_tunnel(name, count=3)
        except Exception as e:
            print("wgm-panel: re-ping %s failed: %s"
                  % (name, type(e).__name__), flush=True)
    threading.Thread(target=_run, daemon=True,
                     name="wgm-reping-" + name).start()


def start_tunnel(name):
    with _mutation_lock:
        if SKIP_SYSTEM:
            return True, "%s start skipped (test mode)" % name
        if not iface_up(name):
            ok, msg = bring_up(name)
            return ok, ("%s is UP — %s" % (name, msg)) if ok else msg
        hs, _rx, _tx = wg_stats(name)
        hs_age = max(0, int(time.time()) - hs) if hs else None
        pf = ping_fields(name)
        state = tunnel_state(True, hs_age, pf["ping_ms"], pf["ping_loss"],
                             pf["ping_ts"] is not None)
        if state != "no_reply":
            return True, "%s is already online" % name
        ok, msg = _wg_down(name)
        if not ok:
            return False, msg
        ok, msg = bring_up(name)
        if not ok:
            return False, msg
        with _ping_lock:
            _ping_results.pop(name, None)
        _reping_soon(name)
        return True, "Restarted %s — checking reply\u2026" % name


def stop_tunnel(name):
    with _mutation_lock:
        if SKIP_SYSTEM:
            return True, "%s stop skipped (test mode)" % name
        if not iface_up(name):
            return True, "%s is already DOWN" % name
        return toggle_tunnel(name)


def restart_tunnel(name):
    with _mutation_lock:
        if SKIP_SYSTEM:
            return True, "%s restart skipped (test mode)" % name
        if iface_up(name):
            ok, msg = _wg_down(name)
            if not ok:
                return False, msg
        ok, msg = bring_up(name)
        return ok, ("%s restarted — %s" % (name, msg)) if ok else msg


def restart_all():
    """Restart every up tunnel; per-tunnel results."""
    with _mutation_lock:
        results = []
        for name in conf_names():
            if SKIP_SYSTEM:
                results.append({"name": name, "ok": True,
                                "message": "skipped (test mode)"})
                continue
            if not iface_up(name):
                results.append({"name": name, "ok": True,
                                "message": "down, left as is"})
                continue
            ok, msg = _wg_down(name)
            if not ok:
                results.append({"name": name, "ok": False, "message": msg})
                continue
            ok, msg = bring_up(name)
            results.append({"name": name, "ok": ok,
                            "message": "restarted" if ok else msg})
        return results


def _validate_wg_key(value, label):
    """WireGuard keys are base64 for exactly 32 bytes (44 chars)."""
    if not isinstance(value, str) or len(value) != 44:
        raise ValueError("%s must be 44 characters (got %d) — "
                         "check the pasted config for extra spaces or a "
                         "truncated key" % (label, len(value or "")))
    try:
        raw = base64.b64decode(value, validate=True)
    except (ValueError, TypeError):
        raise ValueError("%s is not valid base64 — check the pasted "
                         "config" % label)
    if len(raw) != 32 or base64.b64encode(raw).decode() != value:
        raise ValueError("%s must be a base64-encoded 32-byte "
                         "WireGuard key" % label)


def _validate_address(address):
    parts = [p.strip() for p in address.split(",")]
    if not parts or any(not p for p in parts):
        raise ValueError("Address must be an IP or CIDR list "
                         "(got %r)" % address)
    for part in parts:
        if "%" in part:
            raise ValueError("Address %r: zone ids are not supported"
                             % part)
        try:
            iface = ipaddress.ip_interface(part)
        except ValueError:
            raise ValueError("Address %r is not a valid IP/CIDR" % part)
        if iface.ip.is_unspecified or iface.ip.is_multicast:
            raise ValueError("Address %r is not a usable tunnel "
                             "address" % part)


_HOST_LABEL_RE = re.compile(r"^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}"
                            r"[A-Za-z0-9])?$")


def _validate_tunnel_name(name):
    if (not isinstance(name, str) or not NAME_RE.match(name)
            or name in RESERVED or name.startswith("-")):
        raise ValueError("Invalid name: start with a letter/number/_, "
                         "then letters, numbers, - and _ only, max 15 chars")
    if name not in conf_names():
        try:
            ifaces = os.listdir("/sys/class/net")
        except OSError:
            ifaces = []
        if name in ifaces:
            raise ValueError("%s collides with an existing network "
                             "interface" % name)


def _conf_warnings(conf_text, fields):
    """Fields the panel rebuild drops/changes; multi-peer is rejected."""
    peers = len(re.findall(r"(?mi)^\s*\[Peer\]\s*$", conf_text or ""))
    if peers > 1:
        raise ValueError("Multiple [Peer] sections are not supported — "
                         "paste a single-peer config")
    warnings = []
    if fields.get("dns"):
        warnings.append("DNS from the config is not applied "
                        "(panel routing is fwmark-based)")
    mtu = fields.get("mtu")
    if mtu and mtu != "1380":
        warnings.append("MTU %s replaced with panel default 1380" % mtu)
    allowed = re.sub(r"\s+", "", fields.get("allowedips", ""))
    if allowed and allowed not in ("0.0.0.0/0,::/0", "::/0,0.0.0.0/0",
                                   "0.0.0.0/0"):
        warnings.append("AllowedIPs %s (split tunnel) replaced with "
                        "full-tunnel 0.0.0.0/0, ::/0" % fields["allowedips"])
    if fields.get("listenport"):
        warnings.append("ListenPort is not applied")
    ka = fields.get("persistentkeepalive")
    if ka and ka != "15":
        warnings.append("PersistentKeepalive %s replaced with 15" % ka)
    return warnings


def _validate_endpoint_host(host):
    """Return endpoint_ip for a sane IPv4/hostname endpoint host."""
    if re.fullmatch(r"[0-9.]+", host):
        try:
            ip = ipaddress.IPv4Address(host)
        except ValueError:
            raise ValueError("Endpoint host %r is not a valid IPv4 "
                             "address" % host)
        if ip.is_unspecified or ip.is_multicast:
            raise ValueError("Endpoint host %r is not usable" % host)
        return str(ip)
    if ":" in host or host.startswith("["):
        raise ValueError("IPv6 endpoints are not supported")
    if (len(host) > 253 or host.startswith(".") or host.endswith(".")
            or ".." in host
            or not all(_HOST_LABEL_RE.match(lbl)
                       for lbl in host.split("."))):
        raise ValueError("Endpoint host %r is not a valid hostname"
                         % host)
    result = {}

    def _resolve():
        try:
            result["ip"] = socket.gethostbyname(host)
        except OSError:
            result["ip"] = None
    th = threading.Thread(target=_resolve, daemon=True)
    th.start(); th.join(timeout=3)
    ip = result.get("ip")
    if not ip:
        raise ValueError("Cannot resolve %s" % host)
    try:
        addr = ipaddress.IPv4Address(ip)
    except ValueError:
        raise ValueError("Endpoint %s did not resolve to an IPv4 address" % host)
    if addr.is_unspecified or addr.is_multicast:
        raise ValueError("Endpoint host %r is not usable" % host)
    return str(addr)


def make_config_text(name, fields, mark):
    """Build a tunnel config in exactly Outbound's make_config format.
    Returns (text, endpoint_ip) or raises ValueError with the script's message."""
    if not isinstance(fields, dict):
        raise ValueError("Invalid config")
    privkey = fields.get("privatekey", "")
    address = fields.get("address", "")
    pubkey = fields.get("publickey", "")
    endpoint = fields.get("endpoint", "")
    psk = fields.get("presharedkey", "")
    for _v in (privkey, address, pubkey, endpoint, psk):
        if not isinstance(_v, str):
            raise ValueError("Invalid config field type")
    if set(privkey) <= {"."} and privkey or endpoint == "host:port" \
            or set(pubkey) <= {"."} and pubkey:
        raise ValueError("Paste your real config — placeholder detected "
                         "(… values are just the example)")
    _validate_wg_key(privkey, "PrivateKey")
    _validate_wg_key(pubkey, "PublicKey")
    if psk:
        _validate_wg_key(psk, "PresharedKey")
    if not address:
        raise ValueError("No Address in config")
    _validate_address(address)
    endpoint = re.sub(r"\s+", "", endpoint)
    if not endpoint:
        raise ValueError("No Endpoint in config")
    use6 = False
    if ":" in address:
        if v6_enabled():
            use6 = True
        else:
            a4 = ",".join(p.strip() for p in address.split(",") if ":" not in p)
            if not a4:
                raise ValueError("The config has only an IPv6 address, but IPv6 "
                                 "is disabled on this server")
            address = a4
    ep_host, sep, ep_port = endpoint.rpartition(":")
    if not sep or not ep_host or not re.fullmatch(r"[0-9]{1,5}", ep_port or ""):
        raise ValueError("Endpoint must look like host:port (got %r)" % endpoint)
    if not 1 <= int(ep_port) <= 65535:
        raise ValueError("Endpoint port must be 1-65535 (got %s)" % ep_port)
    endpoint_ip = _validate_endpoint_host(ep_host)
    lines = [
        "[Interface]",
        "PrivateKey = " + privkey,
        "Address = " + address,
        "MTU = 1380",
        "Table = off",
        "PostUp = ip route replace blackhole 0.0.0.0/0 metric 4000 table %d" % mark,
        "PostUp = ip route add 0.0.0.0/0 dev %%i table %d" % mark,
        "PostUp = while ip rule del fwmark %d table %d 2>/dev/null; do :; done; "
        "ip rule add fwmark %d table %d" % (mark, mark, mark, mark),
    ]
    if use6:
        lines += [
            "PostUp = ip -6 route replace blackhole ::/0 metric 4000 table %d" % mark,
            "PostUp = ip -6 route add ::/0 dev %%i table %d" % mark,
            "PostUp = while ip -6 rule del fwmark %d table %d 2>/dev/null; do :; done; "
            "ip -6 rule add fwmark %d table %d" % (mark, mark, mark, mark),
        ]
    elif v6_enabled():
        # IPv4-only tunnel on a server that has IPv6: marked IPv6 is dropped
        lines += [
            "PostUp = ip -6 route replace blackhole ::/0 metric 4000 table %d" % mark,
            "PostUp = while ip -6 rule del fwmark %d table %d 2>/dev/null; do :; done; "
            "ip -6 rule add fwmark %d table %d" % (mark, mark, mark, mark),
        ]
    lines += [
        "PostUp = ip rule add to %s table main" % endpoint_ip,
        "PreDown = ip rule del to %s table main" % endpoint_ip,
        "",
        "[Peer]",
        "PublicKey = " + pubkey,
    ]
    if psk:
        lines.append("PresharedKey = " + psk)
    lines += [
        "Endpoint = " + endpoint,
        "AllowedIPs = 0.0.0.0/0, ::/0",
        "PersistentKeepalive = 15",
        "",
    ]
    return "\n".join(lines), endpoint_ip


def _add_tunnel_impl(name, conf_text):
    if not isinstance(conf_text, str):
        raise ValueError("Config must be text")
    _validate_tunnel_name(name)
    path = os.path.join(WG_DIR, name + ".conf")
    if os.path.exists(path):
        raise ValueError("%s already exists - it will NOT be overwritten" % name)
    fields = parse_conf_text(conf_text or "")
    warnings = _conf_warnings(conf_text, fields)
    dup = key_in_use(fields.get("privatekey", ""))
    if dup:
        raise ValueError("This PrivateKey is already used by tunnel %s on this "
                         "server. One key must not be active on two tunnels at "
                         "once. Stopped." % dup)
    mark = find_free_table()
    if mark is None:
        raise ValueError("No free table available")
    text, _ep = make_config_text(name, fields, mark)
    try:
        os.makedirs(WG_DIR, exist_ok=True)
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(text)
        os.chmod(path, 0o600)
    except OSError as e:
        raise ValueError("Could not write %s.conf: %s" % (name, e.strerror or e))
    ok, msg = bring_up(name)
    if not ok:
        try:
            os.unlink(path)
        except OSError:
            pass
        clear_mark_rules(mark)
        raise ValueError("Failed to bring up %s: %s" % (name, msg))
    # verify handshake (Outbound waits up to ~12 s; the panel caps at 6 s)
    hs = 0
    if not SKIP_SYSTEM:
        run(["ping", "-I", name, "-c", "3", "-W", "2", "--", "1.1.1.1"], timeout=8)
        for _ in range(12):
            hs, _rx, _tx = wg_stats(name)
            if hs:
                break
            time.sleep(0.5)
    return {"name": name, "mark": mark, "handshake_ts": hs,
            "handshake": bool(hs), "outbound": xray_outbound(name),
            "warnings": warnings,
            "message": "Up and enabled at boot (wg-quick@%s)%s%s" % (
                name, "" if hs else " — no handshake yet (check endpoint / keys)",
                (" Warning: " + "; ".join(warnings)) if warnings else "")}


def _prune_baks(name, keep=5):
    prefix = name + ".conf."
    try:
        baks = [f for f in os.listdir(WG_DIR)
                if f.startswith(prefix) and f.endswith(".bak")]
    except OSError:
        return
    baks.sort(key=lambda f: os.path.getmtime(os.path.join(WG_DIR, f))
              if os.path.exists(os.path.join(WG_DIR, f)) else 0,
              reverse=True)
    for f in baks[keep:]:
        try:
            os.unlink(os.path.join(WG_DIR, f))
        except OSError:
            pass


def _history_rename(old, new):
    try:
        with _history_lock:
            conn = _history_conn()
            try:
                conn.execute("UPDATE OR IGNORE samples SET tunnel=? "
                             "WHERE tunnel=?", (new, old))
                conn.execute("DELETE FROM samples WHERE tunnel=?", (old,))
                conn.commit()
            finally:
                conn.close()
    except Exception:
        pass


def _history_delete(name):
    try:
        with _history_lock:
            conn = _history_conn()
            try:
                conn.execute("DELETE FROM samples WHERE tunnel=?", (name,))
                conn.commit()
            finally:
                conn.close()
    except Exception:
        pass


def _replace_tunnel_impl(name, conf_text):
    """Replace config in place, keeping name/fwmark. Validates first,
    backs up old .conf (.bak 600, pruned to newest 5), atomic swap,
    restarts if it was up. ANY failure after the swap rolls back to
    the old config and brings it back up. Never returns keys."""
    if not isinstance(conf_text, str):
        raise ValueError("Config must be text")
    path = os.path.join(WG_DIR, name + ".conf")
    if not os.path.exists(path):
        raise ValueError("No such tunnel: %s" % name)
    fields = parse_conf_text(conf_text or "")
    warnings = _conf_warnings(conf_text, fields)
    dup = key_in_use(fields.get("privatekey", ""), skip=name)
    if dup:
        raise ValueError("This PrivateKey is already used by tunnel %s on "
                         "this server. One key must not be active on two "
                         "tunnels at once. Stopped." % dup)
    mark = get_mark(path) or find_free_table()
    if mark is None:
        raise ValueError("No free table available")
    text, _ep = make_config_text(name, fields, mark)
    old_endpoint = get_field(path, "Endpoint")
    was_up = iface_up(name)
    with open(path, "rb") as f:
        old_bytes = f.read()
    stamp = time.strftime("%Y%m%d-%H%M%S")
    backup_path = "%s.%s.bak" % (path, stamp)
    n = 1
    while os.path.exists(backup_path):
        n += 1
        backup_path = "%s.%s-%d.bak" % (path, stamp, n)
    fd = os.open(backup_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL
                 | getattr(os, "O_NOFOLLOW", 0), 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(old_bytes)
        f.flush(); os.fsync(f.fileno())
    os.chmod(backup_path, 0o600)

    def write_conf(data):
        _atomic_write_bytes(path, data, 0o600)

    swapped = False
    try:
        if was_up:
            ok, msg = _wg_down(name)
            if not ok:
                raise ValueError("Could not stop %s: %s" % (name, msg))
        write_conf(text.encode())
        swapped = True
        if was_up or SKIP_SYSTEM:
            ok, msg = bring_up(name)
            if not ok:
                raise ValueError(msg)
        else:
            ensure_failclosed(mark, path)
    except Exception as e:
        if swapped:
            try:
                write_conf(old_bytes)
            except OSError:
                pass
            rok, rmsg = (bring_up(name) if (was_up or SKIP_SYSTEM)
                         else (True, ""))
            raise ValueError(
                "Replace failed (%s). Old config restored%s. "
                "Backup kept at %s" % (
                    e, " and tunnel is back up" if rok
                    else " but bringing it back up also failed: " + rmsg,
                    os.path.basename(backup_path)))
        raise
    _prune_baks(name)
    hs = 0
    if was_up and not SKIP_SYSTEM:
        run(["ping", "-I", name, "-c", "3", "-W", "2", "--", "1.1.1.1"],
            timeout=8)
        for _ in range(12):
            hs, _rx, _tx = wg_stats(name)
            if hs:
                break
            time.sleep(0.5)
    return {"name": name, "mark": mark,
            "old_endpoint": old_endpoint,
            "new_endpoint": fields.get("endpoint", ""),
            "backup": os.path.basename(backup_path),
            "was_up": was_up, "handshake": bool(hs),
            "warnings": warnings,
            "outbound": xray_outbound(name),
            "message": "%s replaced (%s -> %s)%s. Backup: %s%s" % (
                name, old_endpoint or "?", fields.get("endpoint", "?"),
                " and restarted" if was_up else " (tunnel left down)",
                os.path.basename(backup_path),
                (" Warning: " + "; ".join(warnings)) if warnings else "")}


def _rename_tunnel_impl(old, new):
    _validate_tunnel_name(new)
    old_path = os.path.join(WG_DIR, old + ".conf")
    new_path = os.path.join(WG_DIR, new + ".conf")
    if not os.path.exists(old_path):
        raise ValueError("No such tunnel: %s" % old)
    if os.path.exists(new_path):
        raise ValueError("Exists")
    was_up = iface_up(old)
    _rc, enabled_out = run(["systemctl", "is-enabled", "wg-quick@" + old],
                           timeout=5)
    was_enabled = enabled_out.strip() == "enabled"
    mark = get_mark(old_path)
    if was_up:
        ok, msg = _wg_down(old)
        if not ok:
            raise ValueError(msg)
    if was_enabled:
        sys_mutate(["systemctl", "disable", "wg-quick@" + old])
    moved_baks = []
    try:
        os.rename(old_path, new_path)
        prefix = old + ".conf."
        for f in list(os.listdir(WG_DIR)):
            if f.startswith(prefix) and f.endswith(".bak"):
                dest = new + ".conf." + f[len(prefix):]
                os.rename(os.path.join(WG_DIR, f),
                          os.path.join(WG_DIR, dest))
                moved_baks.append((f, dest))
        _history_rename(old, new)
        with _ping_lock:
            if old in _ping_results:
                _ping_results[new] = _ping_results.pop(old)
        if old in _prev_transfer:
            _prev_transfer[new] = _prev_transfer.pop(old)
        if was_up or SKIP_SYSTEM:
            ok, msg = bring_up(new)
            if not ok:
                raise ValueError(msg)
        elif was_enabled:
            rc, _o = sys_mutate(["systemctl", "enable", "wg-quick@" + new])
            if rc != 0:
                raise ValueError("enabling wg-quick@%s failed" % new)
            ensure_failclosed(mark, new_path)
        else:
            ensure_failclosed(mark, new_path)
    except Exception as e:
        # Roll back name, baks, history, ping; restore old state.
        try:
            if os.path.exists(new_path) and not os.path.exists(old_path):
                os.rename(new_path, old_path)
            for f, dest in moved_baks:
                try:
                    os.rename(os.path.join(WG_DIR, dest),
                              os.path.join(WG_DIR, f))
                except OSError:
                    pass
        except OSError:
            pass
        _history_rename(new, old)
        with _ping_lock:
            if new in _ping_results:
                _ping_results[old] = _ping_results.pop(new)
        if new in _prev_transfer:
            _prev_transfer[old] = _prev_transfer.pop(new)
        if was_up or SKIP_SYSTEM:
            bring_up(old)
        elif was_enabled:
            sys_mutate(["systemctl", "enable", "wg-quick@" + old])
        raise ValueError("Rename failed and was rolled back: %s" % e)
    return ("Renamed: %s -> %s. Update the outbound tag in your Xray "
            "panel." % (old, new))


def _remove_tunnel_impl(name):
    path = os.path.join(WG_DIR, name + ".conf")
    if not os.path.exists(path):
        raise ValueError("No such tunnel: %s" % name)
    mark = get_mark(path)
    if iface_up(name):
        ok, msg = _wg_down(name)
        if not ok:
            raise ValueError(msg)
    sys_mutate(["systemctl", "disable", "wg-quick@" + name])
    clear_mark_rules(mark)
    os.unlink(path)
    prefix = name + ".conf."
    try:
        for f in os.listdir(WG_DIR):
            if f.startswith(prefix) and f.endswith(".bak"):
                try:
                    os.unlink(os.path.join(WG_DIR, f))
                except OSError:
                    pass
    except OSError:
        pass
    _history_delete(name)
    _prev_transfer.pop(name, None)
    with _ping_lock:
        _ping_results.pop(name, None)
    return "Removed %s" % name


def add_tunnel(name, conf_text):
    with _mutation_lock:
        return _add_tunnel_impl(name, conf_text)


def replace_tunnel(name, conf_text):
    with _mutation_lock:
        return _replace_tunnel_impl(name, conf_text)


def rename_tunnel(old, new):
    with _mutation_lock:
        return _rename_tunnel_impl(old, new)


def remove_tunnel(name):
    with _mutation_lock:
        return _remove_tunnel_impl(name)


def parse_ping_output(out):
    """(samples, avg_ms, min_ms, max_ms, loss_percent) from ping output."""
    times = [float(x) for x in re.findall(r"time[=<]([0-9.]+) ?ms", out or "")]
    loss = re.search(r"([0-9.]+)% packet loss", out or "")
    return (times,
            round(sum(times) / len(times), 1) if times else None,
            min(times) if times else None,
            max(times) if times else None,
            float(loss.group(1)) if loss else (0.0 if times else 100.0))


def ping_tunnel(name, count=5, interval=0.2):
    """Ping through the tunnel or its endpoint if down. Bounded
    concurrency; host validated and passed after --."""
    with _ping_sem:
        return _ping_tunnel_inner(name, count, interval)


def _ping_tunnel_inner(name, count=5, interval=0.2):
    up = iface_up(name)
    if SKIP_SYSTEM:
        seeded = _test_ping(name) or {}
        result = {"name": name, "target": "1.1.1.1 via " + name, "up": up,
                  "samples": [], "avg_ms": seeded.get("ms"),
                  "min_ms": seeded.get("ms"), "max_ms": seeded.get("ms"),
                  "loss_percent": seeded.get("loss", 100.0)}
        record_ping(name, result)
        return result
    if up:
        cmd = ["ping", "-c", str(count), "-i", str(interval), "-W", "2",
               "-I", name, "--", "1.1.1.1"]
        target = "1.1.1.1 via " + name
    else:
        ep = get_field(os.path.join(WG_DIR, name + ".conf"), "Endpoint")
        host = ep.rsplit(":", 1)[0].strip("[]")
        if (not host or host.startswith("-")
                or not re.fullmatch(r"[A-Za-z0-9._:-]+", host)):
            result = {"name": name, "target": host, "up": up, "samples": [],
                      "avg_ms": None, "min_ms": None, "max_ms": None,
                      "loss_percent": 100.0}
            record_ping(name, result)
            return result
        cmd = ["ping", "-c", str(count), "-i", str(interval), "-W", "2",
               "--", host]
        target = host + " (endpoint, tunnel down)"
    _rc, out = run(cmd, timeout=count * interval + 10)
    times, avg, mn, mx, loss = parse_ping_output(out)
    result = {"name": name, "target": target, "up": up, "samples": times,
              "avg_ms": avg, "min_ms": mn, "max_ms": mx,
              "loss_percent": loss}
    record_ping(name, result)
    return result


def _auto_ping_loop():
    """Absolute schedule: each cycle starts PING_INTERVAL after the
    previous cycle start (staggered within the cycle)."""
    nxt = time.time()
    while True:
        try:
            names = [n for n in conf_names() if iface_up(n)]
        except Exception as e:
            print("wgm-panel: auto-ping scan failed: %s"
                  % type(e).__name__, flush=True)
            names = []
        if not names:
            time.sleep(5)
            nxt = time.time()
            continue
        gap = max(1.0, PING_INTERVAL / len(names))
        for name in names:
            started = time.time()
            try:
                if iface_up(name):
                    ping_tunnel(name, count=3)
            except Exception as e:
                print("wgm-panel: auto-ping %s failed: %s"
                      % (name, type(e).__name__), flush=True)
            time.sleep(max(0.0, gap - (time.time() - started)))
        nxt += PING_INTERVAL
        delay = nxt - time.time()
        if delay < 0:
            nxt = time.time()
        else:
            time.sleep(delay)


def start_auto_ping():
    global _ping_started
    if _ping_started or SKIP_SYSTEM or PING_INTERVAL <= 0:
        return
    _ping_started = True
    threading.Thread(target=_auto_ping_loop, daemon=True,
                     name="wgm-auto-ping").start()


def _check_tunnel_inner(name):
    """Simplified check_tunnel: routing / fail-closed / IPv6 from the kernel."""
    path = os.path.join(WG_DIR, name + ".conf")
    checks = []

    def chk(state, text):
        checks.append({"state": state, "text": text})

    mark = get_mark(path)
    if not mark:
        chk("bad", "no fwmark rule in this config")
        return checks
    up = iface_up(name)
    has6 = tunnel_has_v6(path)
    if up:
        hs, _rx, _tx = wg_stats(name)
        hs_age = max(0, int(time.time()) - hs) if hs else None
        age = ("%ds ago" % hs_age) if hs else "never"
        pf = ping_fields(name)
        st = tunnel_state(True, hs_age, pf["ping_ms"], pf["ping_loss"],
                          pf["ping_ts"] is not None)
        if st == "no_reply":
            chk("bad", "peer not answering: ping no reply, 100%% loss, "
                       "handshake %s" % age)
        elif st == "degraded":
            chk("warn", "degraded: ping loss %s%%, handshake %s"
                        % (round(pf["ping_loss"] or 0), age))
        elif st == "checking":
            chk("info", "interface up, handshake %s, ping checking" % age)
        else:
            chk("ok", "interface up, handshake %s, ping %s ms"
                      % (age, round(pf["ping_ms"] or 0)))
    else:
        chk("warn", "interface is down")
    _rc, out = run(["ip", "route", "get", "1.1.1.1", "mark", str(mark)], timeout=5)
    first = out.splitlines()[0] if out else ""
    if up:
        chk("ok" if ("dev " + name) in first else "bad",
            "IPv4: marked traffic %s %s (%s)" % (
                "goes through" if ("dev " + name) in first else "does NOT use",
                name, first))
    else:
        chk("ok" if "blackhole" in first else "bad",
            "IPv4: tunnel is down and marked traffic %s (%s)" % (
                "is dropped (fail-closed)" if "blackhole" in first else "would LEAK", first))
    _rc, rules = run(["ip", "rule", "show"], timeout=5)
    cnt = len(re.findall(r"lookup %d( |$)" % mark, rules, re.M))
    if cnt == 1:
        chk("ok", "IPv4 rule: one fwmark rule")
    elif cnt == 0:
        chk("bad", "IPv4 rule: the fwmark rule is missing")
    else:
        chk("warn", "IPv4 rule: %d duplicate fwmark rules (harmless)" % cnt)
    _rc, table = run(["ip", "route", "show", "table", str(mark)], timeout=5)
    chk("ok" if "blackhole" in table else "warn",
        "IPv4: blackhole route %s" % ("present" if "blackhole" in table
                                      else "missing yet (old config: run migrate in Outbound)"))
    if v6_enabled():
        _rc, out6 = run(["ip", "-6", "route", "get", "2606:4700:4700::1111",
                         "mark", str(mark)], timeout=5)
        first6 = out6.splitlines()[0] if out6 else ""
        dropped = bool(re.search(r"blackhole|unreachable|prohibit", first6))
        if has6 and up:
            chk("ok" if ("dev " + name) in first6 else "bad",
                "IPv6: marked traffic %s %s (%s)" % (
                    "goes through" if ("dev " + name) in first6 else "does NOT use",
                    name, first6))
        elif has6:
            chk("ok" if dropped else "bad",
                "IPv6: tunnel is down and marked traffic is %s" % (
                    "dropped" if dropped else "would LEAK"))
        else:
            chk("ok" if dropped else "bad",
                "IPv6: %s for this IPv4-only tunnel" % (
                    "dropped (no leak)" if dropped
                    else "would leave through the main table - run migrate"))
    else:
        chk("info", "IPv6 is disabled on this server: nothing can leak")
    return checks


def check_tunnel(name):
    with _check_sem:
        return _check_tunnel_inner(name)


_watchdog_cache = {"ts": 0, "data": None}
_watchdog_lock = threading.Lock()


def watchdog_info():
    """Cached/coalesced ~10s so status polls don't spawn systemctl."""
    now = time.time()
    if (_watchdog_cache["data"] is not None
            and now - _watchdog_cache["ts"] < 10):
        return _watchdog_cache["data"]
    with _watchdog_lock:
        now = time.time()
        if (_watchdog_cache["data"] is not None
                and now - _watchdog_cache["ts"] < 10):
            return _watchdog_cache["data"]
        data = _watchdog_info_inner()
        _watchdog_cache.update(ts=now, data=data)
        return data


def _watchdog_info_inner():
    rc, active = run(["systemctl", "is-active", "wg-watchdog.timer"], timeout=5)
    _rc, enabled = run(["systemctl", "is-enabled", "wg-watchdog.timer"], timeout=5)
    _rc, status = run(["systemctl", "status", "wg-watchdog.timer", "--no-pager"], timeout=5)
    log = ""
    try:
        with open("/var/log/wg-watchdog.log", "rb") as f:
            f.seek(0, os.SEEK_END)
            size = f.tell()
            f.seek(max(0, size - 65536))
            log = "\n".join(f.read().decode(errors="replace")
                            .splitlines()[-50:])
    except OSError:
        _rc, log = run(["journalctl", "-u", "wg-watchdog.service", "-n", "50",
                        "--no-pager"], timeout=8)
    return {"active": active.strip() == "active",
            "enabled": enabled.strip() == "enabled",
            "installed": os.path.exists("/etc/systemd/system/wg-watchdog.timer"),
            "status": status[-2000:], "log": log[-6000:]}


_LOG_ERROR_RE = re.compile(
    r"error|fail|refused|timeout|timed out|unreachable|denied|invalid|"
    r"cannot|unable|no such|not found|exited|dead|broken", re.I)
_LOG_WARN_RE = re.compile(
    r"warn|retry|retrying|handshake.*(stale|old|fail)|no handshake|"
    r"keepalive|restart|down|dropped|loss|slow", re.I)


def classify_log(msg):
    if _LOG_ERROR_RE.search(msg or ""):
        return "error"
    if _LOG_WARN_RE.search(msg or ""):
        return "warn"
    return "info"


def parse_journal_line(line):
    """One journalctl short-iso-precise line -> {ts, level, msg}."""
    line = line.rstrip("\n")
    ts = None
    rest = line
    m = re.match(r"(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2}:\d{2}(?:\.\d+)?)"
                 r"(Z|[+-]\d{2}:?\d{2})?\s+(.*)$", line)
    if m:
        stamp = "%sT%s%s" % (m.group(1), m.group(2),
                              (m.group(3) or "").replace("Z", "+00:00"))
        try:
            from datetime import datetime
            ts = datetime.fromisoformat(stamp).timestamp()
        except ValueError:
            ts = None
        rest = m.group(4)
        # strip "host unit[pid]: " / "host unit: " prefix
        rest = re.sub(r"^\S+\s+[\w@.\-]+(?:\[\d+\])?:\s*", "", rest)
    else:
        # classic syslog "Dec 25 19:30:01 host unit[pid]: msg"
        m = re.match(r"[A-Z][a-z]{2}\s+\d+\s+(\d{2}:\d{2}:\d{2})\s+\S+\s+"
                     r"[\w@.\-]+(?:\[\d+\])?:\s*(.*)$", line)
        if m:
            rest = m.group(2)
            try:
                from datetime import datetime
                now = datetime.now()
                ts = now.replace(
                    hour=int(m.group(1)[:2]), minute=int(m.group(1)[3:5]),
                    second=int(m.group(1)[6:8]), microsecond=0).timestamp()
                if ts > time.time() + 3600:      # year boundary
                    ts -= 365.25 * 86400
            except ValueError:
                ts = None
    msg = rest.strip()
    return {"ts": ts, "level": classify_log(msg), "msg": msg}


def _test_logs(name):
    """Seeded log lines for WGM_SKIP_SYSTEM tests: JSON file named by
    WGM_TEST_LOGS, {tunnel: [{ts, level, msg} | "line", ...]}."""
    path = os.environ.get("WGM_TEST_LOGS")
    if not (SKIP_SYSTEM and path):
        return None
    try:
        with open(path) as f:
            rows = json.load(f).get(name)
        if rows is None:
            return None
        out = []
        for r in rows:
            if isinstance(r, dict):
                msg = str(r.get("msg", ""))
                out.append({"ts": r.get("ts"),
                            "level": r.get("level") or classify_log(msg),
                            "msg": msg})
            else:
                out.append(parse_journal_line(str(r)))
        return out
    except (OSError, ValueError, TypeError, AttributeError):
        return None


def tunnel_log_entries(name, since=None, limit=150):
    """Structured entries {ts, level, msg}, oldest first, last `limit`.
    With `since` (epoch float) only newer entries — live append polling."""
    entries = _test_logs(name)
    if entries is None:
        _rc, out = run(["journalctl", "-u", "wg-quick@" + name,
                        "-n", str(limit), "--no-pager",
                        "-o", "short-iso-precise"], timeout=10)
        entries = [parse_journal_line(l) for l in out.splitlines()
                   if l.strip() and not l.startswith("--")]
    entries = entries[-limit:]
    if since is not None:
        # >= so same-timestamp lines are not lost; client dedupes.
        entries = [e for e in entries
                   if e["ts"] is None or e["ts"] >= since]
    for i, e in enumerate(entries):
        e["seq"] = i
    return entries


def log_diagnosis(info):
    """Heuristic banner for the logs modal, or None when healthy."""
    if info.get("state") == "no_reply" or not info.get("up") \
            or info.get("handshake_age") is None \
            or (info.get("handshake_age") or 0) > 180:
        return {"level": "warn", "title": "The peer is not answering",
                "detail": "The endpoint is not answering (ping no reply / "
                          "no recent handshake), so traffic through this "
                          "tunnel will not pass.",
                "advice": "Check the endpoint server is running, its UDP "
                          "port is open (firewall / provider panel), and "
                          "the config keys still match the server."}
    loss = info.get("ping_loss")
    if loss is not None and loss >= 20:
        return {"level": "warn", "title": "High packet loss",
                "detail": "Ping through this tunnel is losing %d%% of "
                          "packets, so connections will feel slow or "
                          "drop." % round(loss),
                "advice": "Try Restart, check the endpoint server's load "
                          "and network, or replace the config with "
                          "another server."}
    return None


def tunnel_logs_payload(name, since=None):
    info = tunnel_info(name)
    entries = tunnel_log_entries(name, since=since)
    cursor = max([e["ts"] for e in entries if e["ts"]] or [since or 0])
    cursor_seq = entries[-1]["seq"] if entries else -1
    return {
        "name": name,
        "entries": entries,
        "cursor": cursor, "cursor_seq": cursor_seq,
        "diagnosis": log_diagnosis(info),
        "tunnel": {k: info.get(k) for k in
                   ("name", "endpoint", "country", "flag", "up",
                    "state", "state_label", "handshake_age", "ping_ms",
                    "ping_loss", "ping_ts", "mark", "ipv6")},
        "log": "\n".join(e["msg"] for e in entries)[-8000:],
    }


def backup_targz():
    """Tarball of tunnel .conf files only: regular files, no symlinks,
    no directory recursion. Contains private keys by design."""
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tar:
        for n in conf_names():
            path = os.path.join(WG_DIR, n + ".conf")
            try:
                st = os.lstat(path)
            except OSError:
                continue
            if not statmod.S_ISREG(st.st_mode):
                continue
            try:
                fd = os.open(path, os.O_RDONLY
                             | getattr(os, "O_NOFOLLOW", 0))
            except OSError:
                continue
            with os.fdopen(fd, "rb") as f:
                data = f.read()
            info = tarfile.TarInfo(n + ".conf")
            info.size = len(data)
            info.mode = 0o600
            info.mtime = int(st.st_mtime)
            tar.addfile(info, io.BytesIO(data))
    return buf.getvalue()


# --------------------------------------------------------------- terminal ---
TERMINAL_IDLE_TIMEOUT = 30 * 60
TERMINAL_BUFFER_LIMIT = 256 * 1024
_terminals = {}         # session token -> TerminalSession (one shell each)
_terminals_lock = threading.Lock()
_terminal_open_lock = threading.RLock()   # serialize open/close per panel
_terminal_reaper_started = False
TERMINAL_REAP_INTERVAL = 60


def _terminal_audit(event, ip):
    _audit("terminal-" + event, ip or "-")


class TerminalSession:
    """One interactive PTY shell bound to one panel login session."""

    def __init__(self, ip, epoch=1):
        self.ip = ip
        self.epoch = epoch
        self.lock = threading.Lock()
        self.fd_lock = threading.Lock()
        self._close_lock = threading.Lock()
        self.buf = bytearray()
        self.base = 0                # byte offset of buf[0]
        self.last_activity = time.time()
        self.closed = False
        self.fake = SKIP_SYSTEM
        self.proc = None
        self.master = None
        self._fake_line = ""
        if self.fake:
            self._append(b"Outbound test shell (simulated; no root shell "
                         b"in WGM_SKIP_SYSTEM mode)\r\n"
                         b"\x1b[1;32mroot@test\x1b[0m:~# ")
        else:
            self._spawn()
        _terminal_audit("opened", ip)

    def _spawn(self):
        master, slave = pty.openpty()
        self.master = master
        self.resize(100, 30)
        shell = shutil.which("bash") or "/bin/sh"
        cwd = "/root" if os.path.isdir("/root") else "/"
        env = {"PATH": _SAFE_ENV["PATH"], "LANG": "C.UTF-8",
               "TERM": "xterm-256color", "HOME": cwd,
               "USER": "root", "LOGNAME": "root", "SHELL": shell}
        try:
            self.proc = subprocess.Popen(
                [shell, "-l"], stdin=slave, stdout=slave, stderr=slave,
                cwd=cwd, env=env, start_new_session=True, close_fds=True)
        finally:
            os.close(slave)
        try:
            flags = fcntl.fcntl(master, fcntl.F_GETFL)
            fcntl.fcntl(master, fcntl.F_SETFL, flags | os.O_NONBLOCK)
        except OSError:
            pass
        threading.Thread(target=self._reader, daemon=True).start()

    def _reader(self):
        import select as _select
        while not self.closed:
            try:
                r, _, _ = _select.select([self.master], [], [], 1.0)
                if not r:
                    if self.proc is not None and self.proc.poll() is not None:
                        break
                    continue
                chunk = os.read(self.master, 16384)
            except (OSError, ValueError):
                break
            if not chunk:
                break
            self._append(chunk)
        with self.lock:
            self.closed = True
        if self.proc is not None:
            try:
                self.proc.wait(timeout=2)   # reap child
            except Exception:
                pass

    def _append(self, chunk):
        with self.lock:
            self.buf.extend(chunk)
            overflow = len(self.buf) - TERMINAL_BUFFER_LIMIT
            if overflow > 0:
                del self.buf[:overflow]
                self.base += overflow

    @property
    def alive(self):
        if self.fake:
            return not self.closed
        return (not self.closed and self.proc is not None
                and self.proc.poll() is None)

    def touch(self):
        self.last_activity = time.time()

    def expired(self):
        return time.time() - self.last_activity > TERMINAL_IDLE_TIMEOUT

    def write(self, data):
        self.touch()
        raw = data.encode()[:65536]
        if self.fake:
            prompt = b"\x1b[1;32mroot@test\x1b[0m:~# "
            out = bytearray()
            for ch in data:
                if ch in ("\r", "\n"):
                    cmd = self._fake_line.strip()
                    self._fake_line = ""
                    out.extend(b"\r\n")
                    if cmd.startswith("echo "):
                        out.extend(cmd[5:].encode() + b"\r\n")
                    elif cmd == "ls":
                        out.extend(b"\x1b[1;34mdir\x1b[0m  file.txt\r\n")
                    elif cmd == "clear":
                        out.extend(b"\x1b[H\x1b[2J")
                    elif cmd == "exit":
                        out.extend(b"exit\r\n")
                        self.closed = True
                        break
                    elif cmd:
                        out.extend(("bash: %s: command not found\r\n"
                                    % cmd.split()[0]).encode())
                    out.extend(prompt)
                elif ch == "\x03":
                    self._fake_line = ""
                    out.extend(b"^C\r\n" + prompt)
                elif ch == "\x04":
                    if not self._fake_line:
                        out.extend(b"exit\r\n")
                        self.closed = True
                        break
                elif ch == "\x0c":
                    out.extend(b"\x1b[H\x1b[2J" + prompt +
                               self._fake_line.encode())
                elif ch == "\x15":
                    self._fake_line = ""
                    out.extend(b"\r\x1b[K" + prompt)
                elif ch == "\x7f":
                    if self._fake_line:
                        self._fake_line = self._fake_line[:-1]
                        out.extend(b"\b \b")
                elif ch >= " " or ch == "\t":
                    if len(self._fake_line) < 4096:
                        self._fake_line += ch
                        out.extend(ch.encode())
            self._append(bytes(out))
            return
        if not self.alive:
            raise ValueError("shell is not open")
        import select as _select
        view = memoryview(raw)
        deadline = time.time() + 2.0
        with self.fd_lock:
            while view:
                try:
                    n = os.write(self.master, view)
                except BlockingIOError:
                    remaining = deadline - time.time()
                    if remaining <= 0:
                        raise ValueError("terminal write timed out")
                    _select.select([], [self.master], [], remaining)
                    continue
                except InterruptedError:
                    continue
                if n <= 0:
                    raise OSError("terminal write made no progress")
                view = view[n:]

    def resize(self, cols, rows):
        for _v in (cols, rows):
            if _v is not None and (isinstance(_v, bool)
                                   or not isinstance(_v, int)):
                raise ValueError("cols/rows must be integers")
        cols = max(20, min(300, int(cols or 100)))
        rows = max(5, min(120, int(rows or 30)))
        if self.master is not None:
            try:
                fcntl.ioctl(self.master, termios.TIOCSWINSZ,
                            struct.pack("HHHH", rows, cols, 0, 0))
            except OSError:
                pass
        return cols, rows

    def read_since(self, since):
        # Polling is not activity; only input resets the idle timer.
        with self.lock:
            total = self.base + len(self.buf)
            start = max(self.base, min(int(since or 0), total))
            chunk = bytes(self.buf[start - self.base:])
            return {"output": chunk.decode("utf-8", "replace"),
                    "offset": total, "alive": self.alive,
                    "reset": int(since or 0) < self.base}

    def close(self, audit=True):
        with self._close_lock:
            already = self.closed and self.master is None \
                and (self.proc is None or self.proc.poll() is not None)
            self.closed = True
            if self.proc is not None and self.proc.poll() is None:
                try:
                    os.killpg(self.proc.pid, signal.SIGTERM)
                except OSError:
                    pass
                try:
                    self.proc.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    try:
                        os.killpg(self.proc.pid, signal.SIGKILL)
                    except OSError:
                        pass
                    try:
                        self.proc.wait(timeout=2)
                    except Exception:
                        pass
            elif self.proc is not None:
                try:
                    self.proc.wait(timeout=1)   # reap exited child
                except Exception:
                    pass
            with self.fd_lock:
                if self.master is not None:
                    try:
                        os.close(self.master)
                    except OSError:
                        pass
                    self.master = None
            if audit and not already:
                _terminal_audit("closed", self.ip)


def get_terminal(token):
    with _terminals_lock:
        term = _terminals.get(token)
    if term is not None and (term.expired() or not term.alive):
        close_terminal(token)
        return None
    return term


def open_terminal(token, ip, force_new=False):
    # One lock around check-create-register: concurrent opens for the
    # same session can never spawn two shells and orphan one.
    with _terminal_open_lock:
        if force_new:
            close_terminal(token)
        term = get_terminal(token)
        if term is not None:
            term.touch()
            return term
        cfg, _ = load_config()
        term = TerminalSession(ip, epoch=_epoch(cfg))
        with _terminals_lock:
            _terminals[token] = term
        start_terminal_reaper()
        return term


def close_all_terminals():
    with _terminal_open_lock:
        with _terminals_lock:
            tokens = list(_terminals)
    for token in tokens:
        close_terminal(token)


def close_terminal(token):
    with _terminal_open_lock:
        with _terminals_lock:
            term = _terminals.pop(token, None)
        if term is not None:
            term.close()


def _reap_terminals_once():
    """Close idle/dead shells even when nobody polls them again."""
    with _terminals_lock:
        tokens = list(_terminals)
    closed = 0
    cfg, _ = load_config()
    epoch = _epoch(cfg)
    sessions = globals().get("_sessions") or {}
    for token in tokens:
        with _terminals_lock:
            term = _terminals.get(token)
        if term is not None and (term.expired() or not term.alive
                                 or term.epoch != epoch
                                 or token not in sessions):
            close_terminal(token)
            closed += 1
    return closed


def _terminal_reaper_loop():
    while True:
        time.sleep(TERMINAL_REAP_INTERVAL)
        try:
            _reap_terminals_once()
        except Exception as e:
            print("wgm-panel: terminal reaper failed: %s" % e,
                  flush=True)


def start_terminal_reaper():
    global _terminal_reaper_started
    with _terminals_lock:
        if _terminal_reaper_started:
            return
        _terminal_reaper_started = True
    threading.Thread(target=_terminal_reaper_loop, daemon=True,
                     name="wgm-terminal-reaper").start()


atexit.register(lambda: close_all_terminals())


# ------------------------------------------------------------------- UI -----
PAGE = r"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="color-scheme" content="dark light">
<meta name="theme-color" id="themeColor" content="#070707">
<title>Outbound</title>
<style>
*{box-sizing:border-box;margin:0;padding:0}
button,input,textarea{font:inherit;color:inherit}
svg{display:block;flex:none;fill:none;stroke:currentColor;stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round}
[hidden]{display:none!important}
:root{--spring:cubic-bezier(.22,1.2,.36,1);--spring-soft:cubic-bezier(.22,1,.36,1)}
body{min-height:100dvh;overflow-x:clip;font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text","Segoe UI",Inter,system-ui,sans-serif;
-webkit-font-smoothing:antialiased;transition:background .35s ease,color .35s ease}
body[data-t="dark"]{background:#070707;color:#fafafa;--bg:#070707;--s1:#111111;--s2:#181818;--s3:#1f1f1f;
--ln:rgba(255,255,255,.08);--ln2:rgba(255,255,255,.15);--ln3:rgba(255,255,255,.3);--tx:#fafafa;--tx2:#dcdcdc;
--mu:#8e8e8e;--dim:#606060;--faint:#3d3d3d;--sunk:rgba(255,255,255,.05);--field:#0c0c0c;
--lift:0 22px 50px -24px rgba(0,0,0,.95);--wr:#e5a33d;--er:#e5484d}
body[data-t="light"]{background:#f2f2f2;color:#0a0a0a;--bg:#f2f2f2;--s1:#ffffff;--s2:#fafafa;--s3:#f4f4f4;
--ln:rgba(0,0,0,.09);--ln2:rgba(0,0,0,.16);--ln3:rgba(0,0,0,.34);--tx:#0a0a0a;--tx2:#2e2e2e;
--mu:#6b6b6b;--dim:#949494;--faint:#c4c4c4;--sunk:rgba(0,0,0,.045);--field:#ffffff;
--lift:0 22px 46px -26px rgba(0,0,0,.32);--wr:#b45309;--er:#dc2626}
body{--ac:var(--tx);--ac-on:var(--bg);--ok:var(--ac);--spark:var(--ac);
--ac-soft:color-mix(in srgb,var(--ac) 14%,transparent)}
body[data-t="dark"][data-accent="signal"]{--ac:#4cc38a;--ac-on:#07140d}
body[data-t="light"][data-accent="signal"]{--ac:#15803d;--ac-on:#ffffff}
body[data-t="dark"][data-accent="crimson"]{--ac:#d7263d;--ac-on:#ffffff}
body[data-t="light"][data-accent="crimson"]{--ac:#b3001b;--ac-on:#ffffff}
body[data-t="dark"][data-accent="ember"]{--ac:#f6511d;--ac-on:#ffffff}
body[data-t="light"][data-accent="ember"]{--ac:#d9410f;--ac-on:#ffffff}
body[data-t="dark"][data-accent="azure"]{--ac:#41bbd9;--ac-on:#08222a}
body[data-t="light"][data-accent="azure"]{--ac:#1d87a5;--ac-on:#ffffff}
body[data-t="dark"][data-accent="violet"]{--ac:#a78bfa;--ac-on:#1c1033}
body[data-t="light"][data-accent="violet"]{--ac:#7c3aed;--ac-on:#ffffff}
body[data-t="dark"][data-accent="pink"]{--ac:#f472b6;--ac-on:#33091d}
body[data-t="light"][data-accent="pink"]{--ac:#db2777;--ac-on:#ffffff}
.HH .mk,#login .mk{background:var(--ac);color:var(--ac-on)}
button.primary,.sech2 .sb.primary{background:var(--ac);color:var(--ac-on);border-color:transparent}
button.primary:hover,.sech2 .sb.primary:hover{background:var(--ac);color:var(--ac-on);filter:brightness(1.08)}
.RZ .cols i.now{background:var(--ac);opacity:1}
:focus-visible{outline-color:var(--ac)}
::selection{background:color-mix(in srgb,var(--ac) 35%,transparent)}
a{color:var(--tx2)}
button{cursor:pointer;border:1px solid var(--ln);background:var(--s2);color:var(--tx2);
border-radius:10px;padding:7px 13px;font-size:12.5px;font-weight:590;transition:background .2s ease,color .2s ease,border-color .2s ease}
button:hover{background:var(--s3);color:var(--tx);border-color:var(--ln2)}
button.primary{background:var(--ac);color:var(--ac-on);border-color:transparent}
button.primary:hover{background:var(--ac);color:var(--ac-on);filter:brightness(1.08)}
button.danger{color:var(--er)}button.danger:hover{border-color:color-mix(in srgb,var(--er) 45%,transparent)}
button:disabled{opacity:.5;cursor:wait}
input,textarea{width:100%;background:var(--field);border:1px solid var(--ln);border-radius:10px;
padding:10px 12px;font-size:12.5px;color:var(--tx);outline:0;transition:border-color .2s ease}
input:focus,textarea:focus{border-color:var(--ac);box-shadow:0 0 0 3px color-mix(in srgb,var(--ac) 18%,transparent)}
textarea{min-height:150px;font-family:ui-monospace,SFMono-Regular,Menlo,monospace}
label{display:block;font-size:12px;color:var(--mu);margin:14px 0 6px;font-weight:550}
pre{background:var(--field);border:1px solid var(--ln);border-radius:12px;padding:12px;overflow:auto;
max-width:100%;min-width:0;max-height:46dvh;font-size:12px;white-space:pre-wrap;word-break:break-all;color:var(--tx2)}
:focus-visible{outline:2px solid var(--ac);outline-offset:2px;border-radius:4px}
.panel{container-type:inline-size;container-name:pg;max-width:1100px;margin:0 auto;position:relative;z-index:1}
.inner2{padding:0 clamp(12px,3vw,24px) 70px}
.stickH{position:sticky;top:0;z-index:40;margin:0 calc(-1*clamp(12px,3vw,24px));
padding:0 clamp(12px,3vw,24px);background:var(--bg)}
.hz{container-type:inline-size;container-name:hdr}
.HH{display:flex;align-items:center;gap:12px;padding:12px 16px;background:transparent;border-bottom:1px solid var(--ln)}
.HH .mk{width:32px;height:32px;border-radius:10px;background:var(--ac);color:var(--ac-on);display:grid;place-items:center;flex:none}
.HH .mk svg{width:16px;height:16px;fill:none;stroke:currentColor;stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round}
.HH .who{min-width:0;flex:none}
.HH .who b{display:block;font-size:14.5px;font-weight:600;line-height:1.2}
.HH .who small{display:block;font-size:11px;color:var(--dim);margin-top:1px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.HH .sp{flex:1}
.HH .ic2{line-height:0;width:34px;height:34px;border-radius:10px;border:1px solid var(--ln);background:var(--s1);
color:var(--mu);cursor:pointer;display:grid;place-items:center;flex:none;padding:0;
transition:background .22s ease,color .22s ease}
.HH .ic2:hover{background:var(--sunk);color:var(--tx)}
.HH .ic2 svg{width:16px;height:16px;fill:none;stroke:currentColor;stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round}
@container hdr (max-width:700px){.HH .who small{display:none}}
@container hdr (max-width:470px){.HH .who{display:none}}
.dockZ{display:flex;justify-content:center;padding:16px 0 6px}
.dock{display:flex;width:100%;gap:3px;padding:3px;border-radius:13px;border:1px solid var(--ln);background:var(--s2)}
.dock button{flex:1;justify-content:center;display:inline-flex;align-items:center;gap:8px;line-height:1;font-size:12.5px;font-weight:590;
padding:8px 10px;border-radius:10px;border:0;background:transparent;color:var(--mu);
transition:background .2s ease,color .2s ease}
.dock button:hover{color:var(--tx2);background:transparent}
.dock button.on{background:var(--tx);color:var(--bg)}
.dock svg{width:15px;height:15px;flex:none}
.dock .n{font-size:10.5px;font-weight:620;padding:1px 7px;border-radius:7px;background:var(--sunk);
color:var(--mu);font-variant-numeric:tabular-nums}
.dock button.on .n{background:color-mix(in srgb,var(--bg) 22%,transparent);color:var(--bg)}
.dock .n:empty{display:none}
.dock button span{white-space:nowrap}
.dock button:not(.on) span:not(.n){position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%);white-space:nowrap}
.dock button:not(.on) .n{display:none}
@container pg (max-width:720px){.dockZ{padding:14px 0 4px}.dock{display:flex;width:100%}
.dock button{flex:1;justify-content:center;padding:8px 10px}
.dock button:not(.on) span:not(.n){position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%);white-space:nowrap}
.dock button:not(.on) .n{display:none}}
.sectitle{display:flex;align-items:center;gap:9px;margin:22px 0 11px}
.sectitle h3{font-size:12px;font-weight:600;color:var(--dim)}
.sectitle .ln{flex:1;height:1px;background:var(--ln)}
.sech2{display:flex;align-items:center;gap:11px;margin:22px 0 12px}
.sech2 h2{font-size:17px;font-weight:600;letter-spacing:-.028em}
.sech2 .cnt{font-size:11.5px;font-weight:600;padding:3px 10px;border-radius:9px;background:var(--sunk);color:var(--mu)}
.sech2 .sb{font-size:12.5px;font-weight:590;padding:9px 15px;border-radius:11px;background:var(--s1);border:1px solid var(--ln);color:var(--tx)}
.sech2 .sb.primary{background:var(--ac);color:var(--ac-on);border-color:transparent}
.RZ.rates{margin-top:9px;grid-template-columns:repeat(2,1fr)}
.grid3{display:grid;grid-template-columns:repeat(auto-fill,minmax(322px,1fr));gap:14px}
@container pg (max-width:700px){.grid3{grid-template-columns:1fr}}
@container pg (max-width:520px){.sech2{flex-wrap:wrap}.sech2 .sp{display:none}.sech2 h2{flex:1}.sech2 .sb{flex:1;text-align:center}}
.sech2 .sp{flex:1}
.RZ{display:grid;grid-template-columns:repeat(2,1fr);gap:1px;background:var(--ln);
border:1px solid var(--ln);border-radius:15px;overflow:hidden}
.RZ .t4{background:var(--s1);padding:14px 15px 13px;display:flex;flex-direction:column;gap:9px;min-width:0}
.RZ .head6{display:flex;align-items:baseline;gap:9px}
.RZ .k{font-size:11px;color:var(--dim);font-weight:560}
.RZ .v{font-size:24px;font-weight:600;letter-spacing:-.036em;font-variant-numeric:tabular-nums;line-height:1}
.RZ .v em{font-style:normal;font-size:12px;color:var(--mu);font-weight:560;margin-left:2px}
.RZ .cols{display:flex;align-items:flex-end;gap:2px;height:40px;position:relative}
.RZ .cols::before{content:"";position:absolute;left:0;right:0;bottom:32px;height:1px;
background:repeating-linear-gradient(90deg,var(--ln2) 0 3px,transparent 3px 7px)}
.RZ .cols i{flex:1;background:var(--tx2);opacity:.34;border-radius:1.5px;display:block;min-height:2px;
transition:height .45s var(--spring)}
.RZ .cols i.now{opacity:1}
.RZ .s{font-size:11px;color:var(--dim);overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
@container pg (max-width:1000px){.RZ{grid-template-columns:repeat(2,1fr)}}
@container pg (max-width:520px){.RZ .t4{padding:11px 12px 10px}.RZ .head6 .v{font-size:17px}}
@container pg (max-width:430px){.RZ .cols{display:none}}
@keyframes ov-in{from{opacity:0;transform:translateY(6px)}to{opacity:1;transform:none}}
.tk{border:1px solid var(--ln);border-radius:17px;background:var(--s1);padding:18px 18px 14px;
position:relative;overflow:hidden;animation:ov-in .5s var(--spring) both;margin-bottom:16px}
.tk-num{display:block;font-size:42px;font-weight:600;letter-spacing:-.045em;line-height:1;font-variant-numeric:tabular-nums}
.tk-cap{display:block;font-size:12.5px;color:var(--dim);margin-top:9px}
.tk-chips{display:flex;flex-wrap:wrap;gap:7px;margin-top:16px}
.tk-chip{display:inline-flex;align-items:center;gap:7px;font-size:12px;font-weight:600;
padding:7px 12px;border-radius:10px;border:1px solid var(--ln);background:var(--s2);color:var(--tx2);
font-variant-numeric:tabular-nums}
.tk-chip i{width:7px;height:7px;border-radius:50%;flex:none}
.tk-chip i.sent{background:var(--spark)}.tk-chip i.recv{background:var(--ln3)}
.tk-split{display:flex;gap:3px;height:5px;margin:16px 0 4px}
.tk-split i{border-radius:3px;width:var(--w);animation:tk-grow .7s var(--spring) both .12s}
.tk-split i.sent{background:var(--spark)}.tk-split i.recv{background:var(--ln2)}
@keyframes tk-grow{from{width:0}to{width:var(--w)}}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(336px,1fr));gap:16px}
@container pg (max-width:560px){.grid{grid-template-columns:1fr}}
.card{background:var(--s1);border:1px solid var(--ln);border-radius:28px;position:relative;
overflow:hidden;display:flex;flex-direction:column;min-height:344px;
transition:border-color .3s var(--spring),transform .12s ease-out}
.card .mgrid{position:absolute;inset:0;color:var(--tx);opacity:.13;pointer-events:none;
background-image:radial-gradient(currentColor 1px,transparent 1px);background-size:14px 14px;
-webkit-mask-image:linear-gradient(to right,transparent,#000 55%);mask-image:linear-gradient(to right,transparent,#000 55%)}
.card:hover{border-color:var(--ln2)}
.card.off{opacity:.78}
.card .inner{position:relative;z-index:1;display:flex;flex-direction:column;flex:1;padding:19px 22px 16px}
.card .top{display:flex;align-items:center;gap:10px}
.card h3{font-size:15px;font-weight:620;letter-spacing:-.01em;flex:1;min-width:0;
overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.st{display:inline-flex;align-items:center;gap:6px;font-size:11px;font-weight:620;color:var(--mu)}
.st i{width:7px;height:7px;border-radius:50%;background:var(--ln3);flex:none}
.st.up{color:var(--ok)}.st.up i{background:var(--ok)}
.st.up i,.cwBtn.online .dot{animation:dot-pulse 2s ease-out infinite}
@keyframes dot-pulse{
0%{box-shadow:0 0 0 0 color-mix(in srgb,var(--ac) 55%,transparent)}
70%{box-shadow:0 0 0 7px transparent}
100%{box-shadow:0 0 0 0 transparent}}
@media (prefers-reduced-motion:reduce){
.st.up i,.cwBtn .dot{animation:none!important;box-shadow:none!important}}
.st.down{color:var(--er)}.st.down i{background:var(--er)}
.st.degraded{color:var(--wr)}.st.degraded i{background:var(--wr)}
.st.noreply{color:var(--er)}.st.noreply i{background:var(--er)}
.st.checking{color:var(--mu)}.st.checking i{background:var(--ln3);
animation:ct-pulse 1.2s ease-in-out infinite}
.card.state-no_reply{border-color:color-mix(in srgb,var(--er) 45%,transparent)}
.card.state-degraded{border-color:color-mix(in srgb,var(--wr) 45%,transparent)}
.headline .dash{color:var(--dim);font-weight:300}
.headline{height:52px;margin-top:12px;display:flex;align-items:baseline;gap:8px;font-size:46px;font-weight:560;
line-height:1;letter-spacing:-.035em;font-variant-numeric:tabular-nums}
.headline em{font-style:normal;font-size:14px;font-weight:560;letter-spacing:0;color:var(--mu)}
.hcap{height:17px;margin-top:6px;font-size:11.5px;color:var(--mu);font-weight:520;overflow:hidden;
text-overflow:ellipsis;white-space:nowrap;font-variant-numeric:tabular-nums}
canvas.spark{width:100%;height:62px;display:block;margin:auto 0 2px}
.chartNote{font-size:11px;color:var(--dim);font-weight:520;margin:2px 0 4px;
line-height:1.45}
.chartNote[hidden]{display:none}
.chartAxis{display:flex;justify-content:space-between;font-size:10.5px;
color:var(--dim);font-weight:520;margin:0 0 2px;font-variant-numeric:tabular-nums}
.chartAxis[hidden]{display:none}
.mfoot{position:relative;z-index:1;display:flex;flex-wrap:wrap;align-items:center;gap:7px;
min-height:38px;padding:9px 22px;background:var(--s1);border-top:1px solid color-mix(in srgb,var(--tx) 6%,transparent);
font-size:11.5px;color:var(--mu)}
.mfoot button:not(.icBtn){padding:6px 11px;font-size:11.5px;border-radius:9px}
.mcard{background:var(--s1);border:1px solid var(--ln);border-radius:17px;padding:18px;
animation:ov-in .5s var(--spring) both}
.mcard h3{font-size:14.5px;font-weight:620;margin-bottom:6px}
.muted{color:var(--mu);font-size:12.5px;line-height:1.55}
.row{display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin-top:12px}
.up{color:var(--ok)}.down{color:var(--er)}.warn{color:var(--wr)}
.big{font-size:30px;font-weight:600;letter-spacing:-.035em;font-variant-numeric:tabular-nums}
.kv{display:flex;justify-content:space-between;gap:14px;padding:6px 0;border-bottom:1px solid var(--ln);
font-size:12.5px;color:var(--mu)}
.kv:last-child{border-bottom:0}
.kv b{color:var(--tx2);font-weight:600;font-variant-numeric:tabular-nums;text-align:right;overflow-wrap:anywhere;min-width:0}
.kv span{overflow-wrap:anywhere;min-width:0}
.kv2 b,.kv2 span{overflow-wrap:anywhere;min-width:0}
.empty{grid-column:1/-1;border:1px dashed var(--ln2);border-radius:18px;padding:44px 20px;text-align:center}
.empty b{display:block;font-size:14.5px;font-weight:620;margin-bottom:6px}
.empty span{display:block;font-size:12.5px;color:var(--dim);line-height:1.6;max-width:52ch;margin:0 auto 16px}
/* Modals: fixed + inset 0 + margin auto centers on both axes (the global
   *{margin:0} reset otherwise kills the native dialog centering and the
   modal sticks to the top, wider than the phone screen). */
dialog{position:fixed;inset:0;margin:auto;height:fit-content;
background:var(--s1);color:var(--tx);border:1px solid var(--ln2);border-radius:20px;
width:min(560px,calc(100vw - 24px - env(safe-area-inset-left) - env(safe-area-inset-right)));
max-width:calc(100vw - 24px - env(safe-area-inset-left) - env(safe-area-inset-right));
max-height:calc(100vh - 24px - env(safe-area-inset-top) - env(safe-area-inset-bottom));
max-height:calc(100dvh - 24px - env(safe-area-inset-top) - env(safe-area-inset-bottom));
padding:0;box-shadow:var(--lift);overflow:hidden}
dialog::backdrop{background:rgba(0,0,0,.62)}
body[data-t="light"] dialog::backdrop{background:rgba(10,10,10,.34)}
dialog[open]{animation:dlg-in .42s var(--spring) backwards}
@keyframes dlg-in{from{opacity:0;transform:translateY(14px) scale(.985)}to{opacity:1;transform:none}}
#dlgBody{display:flex;flex-direction:column;min-height:0;min-width:0;
max-height:calc(100vh - 26px - env(safe-area-inset-top) - env(safe-area-inset-bottom));
max-height:calc(100dvh - 26px - env(safe-area-inset-top) - env(safe-area-inset-bottom))}
.dh{display:flex;align-items:center;gap:11px;padding:16px 18px;border-bottom:1px solid var(--ln);
position:sticky;top:0;z-index:3;background:var(--s1);flex:none;border-radius:20px 20px 0 0}
.dh .ttl{flex:1;min-width:0;font-size:16px;font-weight:600;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.dh .x{line-height:0;width:32px;height:32px;border-radius:9px;border:1px solid var(--ln);background:transparent;
color:var(--mu);cursor:pointer;display:grid;place-items:center;flex:none;padding:0}
.dh .x:hover{background:var(--sunk);color:var(--tx)}
.dbody{padding:16px 18px 18px;overflow-y:auto;overflow-x:hidden;min-height:0;min-width:0;flex:1;
overscroll-behavior:contain;-webkit-overflow-scrolling:touch}
.dbody pre,.dbody textarea,.dbody input,.dbody img{max-width:100%}
.codeWrap{position:relative;min-width:0}
.codeWrap pre{padding-bottom:54px}
.copyBtn{line-height:1;position:absolute;right:10px;bottom:10px;z-index:2;height:38px;min-width:92px;padding:0 20px;white-space:nowrap;flex:none;
display:inline-flex;align-items:center;justify-content:center;gap:6px;cursor:pointer;
border-radius:13px;background:var(--s2);border:1px solid var(--ln2);
color:var(--mu);font:inherit;font-size:14.5px;font-weight:600;box-shadow:var(--lift);
transition:color .15s,background .15s,border-color .15s}
.copyBtn:hover{background:var(--s3);color:var(--tx)}
.copyBtn:active{transform:scale(.96)}
.copyBtn.ok{color:var(--ac);border-color:color-mix(in srgb,var(--ac) 55%,transparent)}
.copyBtn svg{width:14px;height:14px;flex:none}
#login{width:min(360px,100%);margin:9vh auto 0;border-radius:20px;overflow:hidden;
background:var(--s1);border:1px solid var(--ln2);box-shadow:0 24px 64px -24px rgba(0,0,0,.6);
animation:rise .55s var(--spring) both}
body[data-t="light"] #login{box-shadow:0 8px 24px rgba(0,0,0,.06)}
@keyframes rise{from{opacity:0;transform:translateY(14px) scale(.985)}}
#login .top{display:flex;flex-direction:column;align-items:center;padding:30px 24px 20px;text-align:center}
#login .mk{width:46px;height:46px;border-radius:15px;background:var(--ac);color:var(--ac-on);
display:grid;place-items:center;margin-bottom:14px}
#login .mk svg{width:22px;height:22px;fill:none;stroke:currentColor;stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round}
#login h1{font-size:20px;font-weight:600}
#login .sub{font-size:12.5px;color:var(--dim);margin-top:4px;line-height:1.5}
#login form{display:flex;flex-direction:column;gap:10px;padding:0 24px 22px}
#login label.lb{font-size:12px;color:var(--mu);font-weight:550;margin:0;text-align:left}
#login .field{position:relative;display:flex;align-items:center}
#login input{width:100%;height:44px;padding:0 44px 0 13px;font-size:14px;color:var(--tx);
background:var(--field);border:1px solid var(--ln);border-radius:11px;outline:0;
transition:border-color .22s ease,box-shadow .22s ease;font-variant-numeric:tabular-nums}
#login input::placeholder{color:var(--faint)}
#login input:hover{border-color:var(--ln2)}
#login input:focus{border-color:var(--ac);box-shadow:0 0 0 3px color-mix(in srgb,var(--ac) 18%,transparent)}
#login .toggle{line-height:0;position:absolute;right:6px;width:32px;height:32px;border:0;background:transparent;
color:var(--dim);cursor:pointer;display:grid;place-items:center;border-radius:8px;padding:0}
#login .toggle:hover{color:var(--tx);background:var(--sunk)}
#login .toggle svg{width:17px;height:17px;fill:none;stroke:currentColor;stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round}
#login .err{display:none;align-items:center;gap:7px;font-size:12px;color:var(--er);text-align:left}
#login .err.on{display:flex}
#login .err svg{width:14px;height:14px;flex:none;fill:none;stroke:currentColor;stroke-width:1.6;stroke-linecap:round}
#login .go{height:44px;border-radius:11px;border:0;background:var(--ac);color:var(--ac-on);
font-size:13.5px;font-weight:620;cursor:pointer;display:flex;align-items:center;justify-content:center;gap:8px;
transition:transform .12s ease-out,opacity .2s ease}
#login .go:hover{opacity:.92}#login .go:active{transform:scale(.985)}
#login .go svg{width:15px;height:15px;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
#login .foot{padding:14px 24px 16px;text-align:center;font-size:12.5px;color:var(--dim);
border-top:1px solid var(--ln)}
#login .foot b{color:var(--tx);font-weight:700}
#toast{position:fixed;left:50%;bottom:calc(18px + env(safe-area-inset-bottom,0px));transform:translate(-50%,18px);z-index:140;
display:flex;align-items:flex-start;gap:10px;width:max-content;max-width:min(92vw,420px);box-sizing:border-box;
padding:13px 16px;border-radius:20px;background:var(--s1);color:var(--tx);
border:1px solid var(--ln2);box-shadow:var(--lift);opacity:0;pointer-events:none;
transition:opacity .26s ease,transform .32s var(--spring)}
#toast.on{opacity:1;transform:translate(-50%,0)}
#toast .ic{width:16px;height:16px;flex:none;color:var(--ac)}
#toast .ic svg{width:16px;height:16px;fill:none;stroke:currentColor;stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round}
#toast .tx{font-size:12.5px;line-height:1.5;flex:1;min-width:0;overflow-wrap:break-word;text-align:left}
#toast .ic{margin-top:1px}
#toast.err{border-color:color-mix(in srgb,var(--er) 48%,transparent)}
#toast.err .ic,#toast.err .tx{color:var(--er)}
.dlgErr{display:none;margin-top:12px;padding:11px 13px;border-radius:14px;font-size:12.5px;
line-height:1.55;color:var(--er);background:color-mix(in srgb,var(--er) 10%,transparent);
border:1px solid color-mix(in srgb,var(--er) 42%,transparent);white-space:pre-wrap;word-break:break-word}
.dlgErr.on{display:block}
#toast .life{position:absolute;left:12px;right:12px;bottom:5px;height:1.5px;border-radius:1px;background:var(--sunk);overflow:hidden}
#toast .life i{display:block;height:100%;width:100%;background:var(--ac);transform-origin:left}
#toast.run .life i{animation:drain 3.6s linear forwards}
@keyframes drain{to{transform:scaleX(0)}}
.chk-ok{color:var(--ok)}.chk-bad{color:var(--er)}
.chk-ok,.chk-bad{font-size:12.5px;padding:3px 0}
/* Health check modal: summary pills + per-tunnel glass cards */
.hcSum{display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin-bottom:14px}
.hcSumPill{display:inline-flex;align-items:center;gap:7px;font-size:12.5px;font-weight:650;
padding:7px 13px;border-radius:999px;background:var(--glass2);border:1px solid var(--ln);
box-shadow:var(--spec);color:var(--tx2)}
.hcSumPill i{width:8px;height:8px;border-radius:50%;flex:none;background:var(--ln3)}
.hcSumPill.ok{color:var(--ok)}.hcSumPill.ok i{background:var(--ok)}
.hcSumPill.bad{color:var(--er);border-color:color-mix(in srgb,var(--er) 45%,transparent)}
.hcSumPill.bad i{background:var(--er)}
.hcSumPill.warn{color:var(--wr);border-color:color-mix(in srgb,var(--wr) 45%,transparent)}
.hcSumPill.warn i{background:var(--wr)}
.hcBanner{display:flex;align-items:center;gap:11px;padding:14px 16px;border-radius:20px;
margin-bottom:14px;background:color-mix(in srgb,var(--ac) 13%,transparent);
border:1px solid color-mix(in srgb,var(--ac) 40%,transparent);box-shadow:var(--spec)}
.hcBanner .bic{width:34px;height:34px;border-radius:50%;flex:none;display:grid;place-items:center;
background:color-mix(in srgb,var(--ac) 22%,transparent);color:var(--ac);font-weight:800}
.hcBanner b{display:block;font-size:14.5px;font-weight:650}
.hcBanner span{display:block;font-size:12.5px;color:var(--mu);margin-top:2px;line-height:1.45}
.hcCard{border:1px solid var(--ln);border-radius:22px;background:var(--glass2);
box-shadow:var(--spec);padding:15px 16px 7px;margin-bottom:12px;
animation:lg-in .5s var(--spring-soft) both}
.hcCard.bad{border-color:color-mix(in srgb,var(--er) 52%,transparent);
background:linear-gradient(180deg,color-mix(in srgb,var(--er) 8%,transparent),transparent 55%),var(--glass2)}
.hcCard.warn{border-color:color-mix(in srgb,var(--wr) 52%,transparent);
background:linear-gradient(180deg,color-mix(in srgb,var(--wr) 8%,transparent),transparent 55%),var(--glass2)}
.hcHead{display:flex;align-items:center;gap:11px;padding-bottom:11px;border-bottom:1px solid var(--ln)}
.hcHead .cc{display:inline-grid;place-items:center;min-width:34px;height:28px;padding:0 7px;
border-radius:9px;background:var(--glass2);border:1px solid var(--ln);box-shadow:var(--spec);
font-size:11.5px;font-weight:700;letter-spacing:.04em;color:var(--tx2);flex:none}
.hcHead .hn{flex:1;min-width:0}
.hcHead .hn b{display:block;font-size:14.5px;font-weight:650;overflow:hidden;
text-overflow:ellipsis;white-space:nowrap}
.hcHead .hn small{display:block;font-size:11.5px;color:var(--dim);margin-top:2px;overflow:hidden;
text-overflow:ellipsis;white-space:nowrap}
.hcPill{display:inline-flex;align-items:center;gap:6px;font-size:11.5px;font-weight:700;
padding:5px 11px;border-radius:999px;flex:none;background:var(--sunk);color:var(--mu)}
.hcPill i{width:7px;height:7px;border-radius:50%;background:var(--ln3);flex:none}
.hcPill.ok{color:var(--ok);background:color-mix(in srgb,var(--ok) 14%,transparent)}
.hcPill.ok i{background:var(--ok)}
.hcPill.bad{color:var(--er);background:color-mix(in srgb,var(--er) 14%,transparent)}
.hcPill.bad i{background:var(--er)}
.hcPill.warn{color:var(--wr);background:color-mix(in srgb,var(--wr) 14%,transparent)}
.hcPill.warn i{background:var(--wr)}
.hcRow{display:flex;gap:11px;padding:10px 0;border-bottom:1px solid var(--ln);align-items:flex-start}
.hcRow:last-child{border-bottom:0}
.hcIc{width:23px;height:23px;border-radius:50%;flex:none;display:grid;place-items:center;
font-size:12px;font-weight:800;line-height:1;margin-top:1px;background:var(--sunk);color:var(--mu)}
.hcRow.ok .hcIc{background:color-mix(in srgb,var(--ok) 18%,transparent);color:var(--ok)}
.hcRow.bad .hcIc{background:color-mix(in srgb,var(--er) 18%,transparent);color:var(--er)}
.hcRow.warn .hcIc{background:color-mix(in srgb,var(--wr) 18%,transparent);color:var(--wr)}
.hcTx{flex:1;min-width:0}
.hcTx .hl{display:block;font-size:13px;font-weight:560;color:var(--tx);line-height:1.45;overflow-wrap:anywhere}
.hcRow.bad .hl{color:var(--er)}
.hcTx .hd{display:block;margin-top:3px;font:400 11px/1.55 ui-monospace,SFMono-Regular,Menlo,monospace;
color:var(--dim);overflow-wrap:anywhere}
.hcTx .hh{display:block;margin-top:5px;font-size:12px;line-height:1.5;color:var(--tx2)}
.hcTx .hh b{color:var(--wr);font-weight:700}
.hcRow.bad .hh b{color:var(--er)}
.hcEmpty{text-align:center;padding:34px 18px;color:var(--dim);font-size:13px;line-height:1.6}
/* video-matched additions */
.warnpill{display:inline-flex;align-items:center;gap:8px;font-size:12px;font-weight:600;padding:8px 13px;border-radius:11px;border:1px solid var(--ln);background:var(--s2);color:var(--tx2);margin:2px 0 16px}
.warnpill i{width:8px;height:8px;border-radius:50%;background:var(--wr);flex:none}
.warnpill.ok i{background:var(--ok)}
.warnpill.warn{color:var(--wr);border-color:color-mix(in srgb,var(--wr) 45%,transparent)}
.warnpill.warn i{background:var(--wr)}
.warnpill.bad{color:var(--er);border-color:color-mix(in srgb,var(--er) 45%,transparent)}
.warnpill.bad i{background:var(--er)}
.tk-daily{position:relative}
.tk-bars{display:grid;grid-template-columns:repeat(7,minmax(0,1fr));gap:6px;margin-top:20px}
.tk-bars .bar{display:flex;flex-direction:column;min-width:0;background:none;border:0;
padding:0;margin:0;font:inherit;cursor:pointer;-webkit-tap-highlight-color:transparent}
.tk-bars .track{height:104px;width:100%;display:flex;align-items:flex-end;
justify-content:center;border-bottom:1px solid var(--ln2)}
.tk-bars .bar,.dayCol{border:0!important;border-radius:0!important;
background:none!important;box-shadow:none!important}
.tk-bars .bar:hover,.dayCol:hover{background:none!important;transform:none}
.tk-bars .bar:active,.dayCol:active{transform:none}
.tk-bars .bar i{position:relative;display:block;width:min(44px,100%);overflow:hidden;
background:linear-gradient(180deg,color-mix(in srgb,var(--ac) 42%,#fff 18%) 0%,
color-mix(in srgb,var(--ac) 72%,transparent) 34%,
color-mix(in srgb,var(--ac) 88%,#000 12%) 100%);
border:1px solid color-mix(in srgb,var(--ac) 65%,#fff 22%);border-bottom:0;
border-radius:10px 10px 0 0;
box-shadow:inset 0 1px 0 rgba(255,255,255,.55),inset 0 10px 18px -8px rgba(255,255,255,.5),
inset 0 -14px 22px -12px rgba(0,0,0,.45),0 0 18px -4px color-mix(in srgb,var(--ac) 55%,transparent);
transition:height .5s var(--spring),background .25s ease}
.tk-bars .bar i::before{content:"";position:absolute;left:-60%;top:-7px;width:220%;height:14px;
border-radius:42% 58% 55% 45%/100% 100% 0 0;
background:linear-gradient(180deg,rgba(255,255,255,.5),rgba(255,255,255,.06));
animation:liqWave 3.6s ease-in-out infinite alternate}
.tk-bars .bar i::after{content:"";position:absolute;inset:0;
background:linear-gradient(105deg,transparent 30%,rgba(255,255,255,.28) 48%,transparent 62%);
background-size:220% 100%;animation:liqShine 4.5s ease-in-out infinite}
@keyframes liqWave{from{transform:translateX(-4%) rotate(-1.2deg)}to{transform:translateX(4%) rotate(1.2deg)}}
@keyframes liqShine{0%,55%{background-position:120% 0}85%,100%{background-position:-60% 0}}
.tk-bars .bar.sel i{background:linear-gradient(180deg,color-mix(in srgb,var(--ac) 55%,#fff 8%),
color-mix(in srgb,var(--ac) 62%,#000) 45%,color-mix(in srgb,var(--ac) 42%,#000))}
@media (prefers-reduced-motion:reduce){.tk-bars .bar i::before,.tk-bars .bar i::after,
.dayCol .bars i::before,.dayCol .bars i::after{animation:none!important}}
.tk-bars .dl{margin-top:9px;font-size:11px;color:var(--dim);text-align:center;
white-space:nowrap;overflow:hidden;text-overflow:ellipsis;
font-variant-numeric:tabular-nums}
.tk-bars .bar.today .dl{color:var(--ac);font-weight:600}
.tk-bars .bar.nodata .dl{opacity:.5}
.tk-bars .bar.sel .dl{color:var(--ac);font-weight:750;opacity:1}
.dayTip{position:absolute;z-index:6;width:152px;transform:translateX(-50%);
padding:10px 12px;border-radius:16px;background:var(--glass);
border:1px solid var(--ln2);box-shadow:var(--spec),var(--lift);
-webkit-backdrop-filter:blur(22px) saturate(175%);
backdrop-filter:blur(22px) saturate(175%);pointer-events:none;
animation:dayTipIn .35s var(--spring) both}
@keyframes dayTipIn{from{opacity:0;transform:translateX(-50%) translateY(6px) scale(.94)}
to{opacity:1;transform:translateX(-50%)}}
.dayTip b{display:block;font-size:12.5px;font-weight:700;color:var(--tx);margin-bottom:5px}
.dayTip span{display:flex;justify-content:space-between;gap:10px;font-size:12px;
color:var(--mu);line-height:1.55;font-variant-numeric:tabular-nums}
.dayTip span b{display:inline;margin:0;font-size:12px;color:var(--tx2)}
.dayTip .tot{border-top:1px solid var(--ln);margin-top:4px;padding-top:4px}
.dayTip .note{font-size:12px;color:var(--mu);line-height:1.5}
.tk-collect{margin-top:8px;font-size:12px;color:var(--dim)}
.actGrid{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);
grid-template-rows:minmax(0,1fr) minmax(0,1fr);gap:0;margin-bottom:16px;
background:var(--s1);border:1px solid var(--ln);border-radius:28px;overflow:hidden;
animation:ov-in .5s var(--spring) both}
.actCard{display:flex;align-items:center;gap:13px;text-align:left;background:transparent;
border:0;border-radius:0;padding:18px;cursor:pointer;font:inherit;min-width:0;min-height:72px;
height:100%;width:100%;transition:background .2s ease}
.actCard:nth-child(odd){border-right:1px solid var(--ln)}
.actCard:nth-child(-n+2){border-bottom:1px solid var(--ln)}
.actCard:hover{background:var(--s2)}
.actCard .aic{width:38px;height:38px;border-radius:11px;background:var(--sunk);
border:1px solid var(--ln);display:grid;place-items:center;color:var(--tx2);flex:none}
.actCard .aic svg{width:18px;height:18px;fill:none;stroke:currentColor;stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round}
.actCard .atx{min-width:0;flex:1}
.actCard b{display:block;font-size:14.5px;font-weight:620;color:var(--tx);
white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.actCard .adesc{display:block;margin-top:2px;font-size:12px;line-height:1.35;
color:var(--mu);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
@container pg (max-width:520px){.actCard{padding:15px 13px;gap:10px}
.actCard .aic{width:34px;height:34px}.actCard b{font-size:13.5px}
.actCard .adesc{font-size:11.5px}}
.srvCard{padding:0;overflow:hidden}
.infoGrid{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:0}
.kv2{padding:15px 18px;border-bottom:1px solid var(--ln);min-width:0}
.kv2:nth-child(odd){border-right:1px solid var(--ln)}
.kv2:nth-last-child(-n+2){border-bottom:0}
.kv2 span{display:block;font-size:12.5px;color:var(--mu);font-weight:550;margin-bottom:5px}
.kv2 b{display:block;font-size:15px;font-weight:620;color:var(--tx);
font-variant-numeric:tabular-nums;overflow-wrap:anywhere;line-height:1.35}
.card .cc{display:inline-grid;place-items:center;min-width:30px;height:24px;padding:0 6px;border-radius:7px;background:var(--sunk);border:1px solid var(--ln);font-size:11px;font-weight:700;letter-spacing:.04em;color:var(--tx2);flex:none}
.card .cap2{font-size:11.5px;color:var(--dim);margin-top:3px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.chips{display:flex;align-items:center;gap:6px;flex-wrap:wrap;margin-top:13px}
.chip{font-size:10.5px;font-weight:650;letter-spacing:.02em;padding:4px 9px;border-radius:8px;background:var(--sunk);color:var(--tx2)}
.cwWrap{margin-left:auto;position:relative;flex:none}
.cwBtn{line-height:1;margin-left:0;border:1px solid var(--ln);background:var(--s2);color:var(--tx);
display:inline-flex;align-items:center;gap:6px;padding:6px 11px;border-radius:9px;
font-size:11.5px;font-weight:600;cursor:pointer}
.cwBtn:hover{background:var(--s3);color:var(--tx)}
.cwBtn svg{width:12px;height:12px;flex:none;color:var(--mu)}
.cwBtn .dot{width:7px;height:7px;border-radius:50%;background:var(--ok);flex:none}
.cwBtn.degraded .dot{background:var(--wr);animation:none}
.cwBtn.noreply .dot{background:var(--er);animation:none}
.cwBtn.down .dot{background:var(--ln3);animation:none}
.cwBtn.checking .dot{background:var(--ln3);animation:ct-pulse 1.2s ease-in-out infinite}
.cwMenu{position:absolute;right:0;top:calc(100% + 8px);z-index:40;
width:min(232px,calc(100vw - 24px));max-height:calc(100dvh - 24px);overflow-y:auto;
padding:8px;background:var(--s1);border:1px solid var(--ln2);border-radius:18px;
box-shadow:var(--lift);transform-origin:top right;
animation:cw-in .32s var(--spring) both}
@keyframes cw-in{from{opacity:0;transform:scale(.94) translateY(-6px)}to{opacity:1;transform:none}}
.cwMenu.portal,.menu.portal{position:fixed;right:auto;bottom:auto;top:0;left:0;
z-index:120;margin:0}
.menu.portal{animation:cw-in .32s var(--spring) both;transform-origin:top right}
.cwMenu .cwTitle{font-size:13px;font-weight:600;color:var(--dim);padding:10px 12px 8px}
.cwMenu button{display:flex;align-items:center;width:100%;text-align:left;border:0;
background:transparent;padding:11px 12px;border-radius:11px;font-size:14.5px;
font-weight:560;color:var(--tx);cursor:pointer}
.cwMenu button:hover{background:var(--sunk)}
.cwMenu button .sel{margin-left:auto;width:8px;height:8px;border-radius:50%;
background:var(--ac);opacity:0;flex:none}
.cwMenu button.on .sel{opacity:1}
.cwMenu button .cwLbl{display:flex;flex-direction:column;gap:2px;min-width:0}
.cwMenu button .cwSub{font-size:11.5px;font-weight:400;color:var(--dim);
white-space:nowrap}
.cwMenu button:disabled{cursor:not-allowed}
.cwMenu button:disabled:hover{background:transparent}
.route{display:flex;align-items:center;gap:8px;font:400 11.5px/1.4 ui-monospace,SFMono-Regular,Menlo,monospace;color:var(--mu);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;margin-top:10px}
.route b{color:var(--tx2);font-weight:600}
.mfoot .tot{font-variant-numeric:tabular-nums;margin-right:auto}
.mfoot .icBtn{width:36px;height:36px;flex:none;padding:0;line-height:0;border-radius:11px;
display:flex;align-items:center;justify-content:center}
.mfoot .icBtn svg{width:19px;height:19px;display:block;flex:none}
.menuWrap{position:relative}
.menu{position:absolute;right:0;bottom:40px;z-index:30;min-width:190px;padding:6px;background:var(--s1);border:1px solid var(--ln2);border-radius:13px;box-shadow:var(--lift)}
.menu button{display:flex;width:100%;text-align:left;border:0;background:transparent;padding:9px 11px;border-radius:9px;font-size:12.5px;color:var(--tx2)}
.menu button:hover{background:var(--sunk);color:var(--tx)}
.menu button.danger{color:var(--er)}
.steps{display:flex;align-items:center;gap:0;margin:4px 0 18px}
.steps .stp{display:flex;align-items:center;gap:8px;font-size:12px;font-weight:600;color:var(--dim)}
.steps .stp i{width:24px;height:24px;border-radius:50%;display:grid;place-items:center;font-style:normal;font-size:11.5px;border:1px solid var(--ln2);color:var(--mu);background:var(--s2);flex:none}
.steps .stp.on{color:var(--tx)}.steps .stp.on i{background:var(--tx);color:var(--bg);border-color:var(--tx)}
.steps .stp.done i{background:var(--ac);color:var(--ac-on);border-color:transparent}
.steps .sln{flex:1;height:1px;background:var(--ln2);margin:0 10px;min-width:14px}
.optCard{border:1px solid var(--ln);border-radius:15px;padding:15px;background:var(--s2);margin-bottom:12px}
.optCard.sel{border-color:var(--ac);box-shadow:0 0 0 1px var(--ac)}
.optCard b{display:block;font-size:14px;font-weight:620;margin-bottom:4px}
.optCard p{font-size:12.5px;color:var(--mu);line-height:1.55}
.dlgFoot{display:flex;align-items:center;justify-content:flex-end;gap:9px;margin-top:18px;flex-wrap:nowrap;
position:sticky;bottom:-18px;padding:12px 0 18px;background:var(--s1);z-index:2}
.dlgFoot .cnt{flex:1 1 auto;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.dlgFoot button{flex:none;display:inline-flex;align-items:center;justify-content:center;gap:6px;
height:42px;min-width:92px;padding:0 20px;white-space:nowrap;line-height:1;border-radius:999px}
.dlgFoot button svg{width:15px;height:15px;flex:none}
.dlgFoot button.ok{color:var(--ac);border-color:color-mix(in srgb,var(--ac) 55%,transparent)}
.dlgFoot .primary{min-width:118px;padding:0 16px;border-radius:999px}
#metCopyAll{min-width:118px}
.menu{min-width:min(220px,calc(100vw - 24px));max-width:calc(100vw - 24px);
max-height:calc(100dvh - 24px);overflow-y:auto;padding:7px;border-radius:15px}
.menu button{align-items:center;gap:12px;padding:10px 12px;font-size:13.5px;line-height:1}
.menu button svg{width:16px;height:16px;flex:none;fill:none;stroke:currentColor;stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round;color:var(--mu)}
.menu button.danger svg{color:var(--er)}
.menu .mdiv{height:1px;background:var(--ln);margin:6px 8px}
.termHead{flex-wrap:wrap}.termHead .sp{flex:1}
.termPill{font-size:11.5px;font-weight:600;padding:3px 10px;border-radius:9px;background:var(--sunk);color:var(--mu)}
.termPill.open{color:var(--ac);background:color-mix(in srgb,var(--ac) 13%,transparent)}
.termPill.connecting{color:var(--wr);background:color-mix(in srgb,var(--wr) 13%,transparent)}
.termPill.closed{color:var(--er);background:color-mix(in srgb,var(--er) 13%,transparent)}
.termTools{display:flex;gap:6px;flex-wrap:wrap}
.termBtn{min-width:38px;height:38px;padding:0 11px;border-radius:11px;display:inline-flex;align-items:center;gap:7px;justify-content:center;font-weight:650;line-height:1;touch-action:manipulation;-webkit-tap-highlight-color:transparent;user-select:none;-webkit-user-select:none}
.termBtn svg{width:16px;height:16px}
.termBtn.newShell{background:var(--s1)}
@container pg (max-width:560px){.termBtn.newShell span{display:none}}
.termWin{border:1px solid var(--ln2);border-radius:16px;overflow:hidden;background:var(--s1);display:flex;flex-direction:column}
.termWrap{display:flex;flex-direction:column;min-width:0}
.termWrap:fullscreen{background:var(--bg);padding:10px;box-sizing:border-box}
.termWrap:fullscreen .termWin{flex:1;min-height:0}
.termWrap:fullscreen .termBody{height:auto;flex:1;min-height:0}
/* iPhone Safari has no element.requestFullscreen: CSS fake-fullscreen.
   The wrap (toolbar + window + key bar) goes fixed over everything. */
.termWrap.fakeFull{position:fixed;inset:0;z-index:200;background:var(--bg);box-sizing:border-box;
padding:calc(10px + env(safe-area-inset-top)) calc(10px + env(safe-area-inset-right)) calc(10px + env(safe-area-inset-bottom)) calc(10px + env(safe-area-inset-left))}
.termWrap.fakeFull .termWin{flex:1;min-height:0}
.termWrap.fakeFull .termBody{height:auto;flex:1;min-height:0}
body.termFakeFull{overflow:hidden}
.termBar{display:flex;align-items:center;gap:12px;padding:10px 14px;border-bottom:1px solid var(--ln);background:var(--s1)}
.termBar .lights{display:flex;gap:6px}
.termBar .lights i{width:11px;height:11px;border-radius:50%;background:var(--ln2)}
.termWin.open .termBar .lights i:nth-child(1){background:#ff5f57}
.termWin.open .termBar .lights i:nth-child(2){background:#febc2e}
.termWin.open .termBar .lights i:nth-child(3){background:#28c840}
.termBar .tt{flex:1;min-width:0;display:flex;align-items:baseline;gap:8px;justify-content:center}
.termBar .tt b{font:600 12px/1 ui-monospace,SFMono-Regular,Menlo,monospace;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.termBar .tt small{font-size:10.5px;color:var(--dim)}
.termBar .led{width:8px;height:8px;border-radius:50%;background:var(--ln3);flex:none}
.termWin.open .termBar .led{background:var(--ac);box-shadow:0 0 0 3px color-mix(in srgb,var(--ac) 20%,transparent)}
.termWin.connecting .termBar .led{background:var(--wr);animation:ct-pulse 1s infinite}
.termWin.closed .termBar .led{background:var(--er)}
@keyframes ct-pulse{50%{opacity:.35}}
.termBody{position:relative;height:clamp(360px,calc(100dvh - 330px),900px);min-height:300px;background:#0a0a0a;padding:10px 4px 6px 12px;display:flex}
#termOut{flex:1;width:100%;max-height:none;border:0;border-radius:0;background:transparent;color:#fafafa;padding:0;white-space:pre;word-break:normal;overflow:auto;font-family:ui-monospace,"SF Mono","JetBrains Mono","Cascadia Code",Menlo,Consolas,"DejaVu Sans Mono",monospace;line-height:1.18;scrollbar-width:thin}
#termOut .cur{background:var(--ac);color:#0a0a0a;animation:term-blink 1.06s step-end infinite}
@keyframes term-blink{50%{background:transparent;color:inherit}}
#termInput{position:absolute;inset:0;width:100%;height:100%;opacity:0;border:0;border-radius:0;padding:0;resize:none;background:transparent;color:transparent;caret-color:transparent}
.termKeys{display:none;gap:6px;padding:8px;overflow-x:auto;border-top:1px solid var(--ln);background:var(--s1);scrollbar-width:none}
.termKeys::-webkit-scrollbar{display:none}
.termWin.open .termKeys{display:flex}
.termKeys button{font:600 11.5px/1 ui-monospace,SFMono-Regular,Menlo,monospace;flex:none;padding:9px 11px;border-radius:9px;border:1px solid var(--ln);background:var(--s2);color:var(--tx2);cursor:pointer;touch-action:manipulation;-webkit-tap-highlight-color:transparent;user-select:none;-webkit-user-select:none}
.termKeys button:active{background:var(--ln)}
.termClosed{position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:10px;text-align:center;padding:24px;background:#0a0a0a;color:#fafafa}
.termClosed .tic{width:64px;height:64px;border-radius:18px;display:grid;place-items:center;margin-bottom:4px;background:var(--s2);border:1px solid var(--ln2);color:var(--ac);font:600 22px/1 ui-monospace,SFMono-Regular,Menlo,monospace}
.termClosed h3{font-size:15px;font-weight:600}
.termClosed p{font-size:12px;color:var(--dim);line-height:1.6;max-width:52ch}
.termClosed .openShell{line-height:1;margin-top:6px;background:#fff;color:#000;border-color:#fff;border-radius:11px;padding:10px 16px;font-size:13px;font-weight:650;display:inline-flex;align-items:center;gap:8px}
.termClosed .openShell svg{width:15px;height:15px}
.termClosed .tfoot{display:inline-flex;align-items:center;gap:6px;font-size:10.5px;color:var(--faint);margin-top:4px}
.termClosed .tfoot svg{width:13px;height:13px}
/* Tunnel logs modal (BackPack layout) */
dialog.wide{width:min(760px,calc(100vw - 24px - env(safe-area-inset-left) - env(safe-area-inset-right)))}
.dh .cc{display:inline-grid;place-items:center;min-width:34px;height:28px;padding:0 7px;border-radius:8px;background:var(--sunk);border:1px solid var(--ln);font-size:11.5px;font-weight:700;letter-spacing:.04em;color:var(--tx2);flex:none}
.dh .ttl2{flex:1;min-width:0}
.dh .ttl2 b{display:block;font-size:16px;font-weight:650;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.dh .ttl2 small{display:block;font-size:11.5px;color:var(--dim);margin-top:2px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.logSeg{display:flex;gap:2px;padding:3px;border-radius:12px;background:var(--sunk);margin-bottom:12px}
.logSeg button{flex:1;font-size:12.5px;font-weight:600;padding:8px 0;border-radius:9px;border:0;background:transparent;color:var(--mu);cursor:pointer;line-height:1}
.logSeg button.on{background:var(--s1);color:var(--tx);box-shadow:0 1px 4px rgba(0,0,0,.25)}
.logSeg button .n{opacity:.65;font-weight:550;margin-left:5px;font-variant-numeric:tabular-nums}
.logBar{display:flex;align-items:center;gap:8px;margin-bottom:12px;flex-wrap:wrap}
.logLive{display:inline-flex;align-items:center;gap:7px;font-size:12.5px;font-weight:650;color:var(--ok);margin-right:auto}
.logLive i{width:8px;height:8px;border-radius:50%;background:var(--ok);animation:dot-pulse 2s ease-out infinite}
.logLive.paused{color:var(--mu)}.logLive.paused i{background:var(--ln3);animation:none}
.logBar button{line-height:1;padding:9px 15px;border-radius:999px;font-size:12.5px;font-weight:600;display:inline-flex;align-items:center;justify-content:center;gap:6px;white-space:nowrap;flex:none;min-width:118px}
.logBar button svg,.logFoot button svg{width:15px;height:15px;flex:none}
.logBar button.ok,.logFoot button.ok{color:var(--ac)}
.diag{position:relative;border:1px solid color-mix(in srgb,var(--wr) 45%,transparent);
background:color-mix(in srgb,var(--wr) 10%,transparent);border-radius:15px;padding:14px 42px 14px 15px;margin-bottom:12px}
.diag .dt{display:flex;align-items:center;gap:9px;font-size:13.5px;font-weight:650;color:var(--wr)}
.diag .dt svg{width:16px;height:16px;flex:none;fill:none;stroke:currentColor;stroke-width:1.7;stroke-linecap:round;stroke-linejoin:round}
.diag p{font-size:12.5px;color:var(--tx2);line-height:1.55;margin-top:7px}
.diag .ddiv{height:1px;background:color-mix(in srgb,var(--wr) 30%,transparent);margin:11px 0}
.diag .dx{position:absolute;top:9px;right:9px;width:28px;height:28px;border:0;border-radius:8px;background:transparent;color:var(--mu);cursor:pointer;display:grid;place-items:center;padding:0;line-height:0}
.diag .dx:hover{background:var(--sunk);color:var(--tx)}
.logList{border:1px solid var(--ln);border-radius:15px;background:var(--sunk);
height:min(46dvh,460px);min-height:220px;overflow-y:auto;overflow-x:hidden;padding:8px 0;
overscroll-behavior:contain;-webkit-overflow-scrolling:touch}
.logRow{display:grid;grid-template-columns:74px 52px 1fr;gap:10px;padding:4px 14px;
font:400 11.5px/1.55 ui-monospace,SFMono-Regular,Menlo,monospace;align-items:baseline}
.logRow .lt{color:var(--dim);font-variant-numeric:tabular-nums;white-space:nowrap}
.logRow .ll{font-weight:650;text-transform:uppercase;font-size:10px;letter-spacing:.05em}
.logRow .ll.error{color:var(--er)}.logRow .ll.warn{color:var(--wr)}.logRow .ll.info{color:var(--dim)}
.logRow .lm{color:var(--tx2);white-space:pre-wrap;word-break:break-word;min-width:0}
.logEmpty{padding:34px 18px;text-align:center;color:var(--dim);font-size:12.5px;line-height:1.6}
.logFoot{display:flex;align-items:center;gap:9px;margin-top:14px;flex-wrap:wrap}
.logFoot .cnt{margin-right:auto;font-size:12px;color:var(--dim);font-variant-numeric:tabular-nums}
.logFoot button{line-height:1;padding:10px 16px;border-radius:999px;font-size:12.5px;font-weight:600;display:inline-flex;align-items:center;justify-content:center;gap:6px;white-space:nowrap;flex:none}
/* Tunnel details modal (BackPack layout) */
.statePill{display:inline-flex;align-items:center;gap:7px;font-size:12px;font-weight:650;
padding:5px 12px;border-radius:999px;background:var(--sunk);color:var(--mu);flex:none}
.statePill i{width:8px;height:8px;border-radius:50%;background:var(--ln3)}
.statePill.on{color:var(--ok)}.statePill.on i{background:var(--ok);animation:dot-pulse 2s ease-out infinite}
.statePill.degraded{color:var(--wr)}.statePill.degraded i{background:var(--wr)}
.statePill.noreply,.statePill.down{color:var(--er)}
.statePill.noreply i,.statePill.down i{background:var(--er)}
.statePill.checking{color:var(--mu)}
.statePill.checking i{background:var(--ln3);animation:ct-pulse 1.2s ease-in-out infinite}
.metLegend{display:flex;gap:16px;font-size:12px;color:var(--mu);font-weight:600;margin-bottom:8px}
.metLegend span{display:inline-flex;align-items:center;gap:7px}
.metLegend i{width:11px;height:11px;border-radius:3.5px;background:var(--ac)}
.metLegend .upL i{background:var(--faint)}
.metChart{width:100%;height:150px;display:block;border:1px solid var(--ln);
border-radius:15px;background:var(--sunk)}
.metAxis{display:flex;justify-content:space-between;font-size:10.5px;color:var(--dim);
margin-top:6px;font-variant-numeric:tabular-nums}
.metSec{font-size:12px;font-weight:700;letter-spacing:.06em;text-transform:uppercase;
color:var(--dim);margin:20px 0 8px}
.metBig{display:flex;align-items:baseline;gap:10px;padding:7px 0;border-bottom:1px solid var(--ln);font-size:13px;color:var(--mu)}
.metBig b{margin-left:auto;color:var(--tx);font-size:17px;font-weight:650;font-variant-numeric:tabular-nums;text-align:right}
.metBig .arr{display:inline-grid;place-items:center;width:22px;height:22px;border-radius:7px;
background:color-mix(in srgb,var(--ac) 16%,transparent);color:var(--ac);font-size:13px;flex:none;align-self:center}
.metCard{border:1px solid var(--ln);border-radius:15px;background:var(--s2);padding:15px;margin-top:8px}
.metCard b{display:block;font-size:14px;font-weight:620;margin-bottom:4px}
.metCard p{font-size:12.5px;color:var(--mu);line-height:1.55}
.metCard button{line-height:1;padding:10px 16px;border-radius:11px;font-size:12.5px;font-weight:600;margin-top:12px}
.dayBars{position:relative;display:grid;grid-template-columns:repeat(7,minmax(0,1fr));gap:6px;align-items:end;
border:1px solid var(--ln);border-radius:15px;background:var(--sunk);padding:14px 8px 10px}
.dayCol{display:flex;flex-direction:column;align-items:center;gap:5px;min-width:0;
background:none;border:0;padding:0;margin:0;font:inherit;cursor:pointer;
-webkit-tap-highlight-color:transparent}
.dayCol .bars{display:flex;align-items:flex-end;justify-content:center;gap:3px;height:74px;
width:100%;border-bottom:1px solid var(--ln2)}
.dayCol .bars i{position:relative;overflow:hidden;width:9px;flex:none;
border-radius:4px 4px 0 0;border:1px solid color-mix(in srgb,var(--ac) 60%,#fff 20%);border-bottom:0;
background:linear-gradient(180deg,color-mix(in srgb,var(--ac) 45%,#fff 16%),
color-mix(in srgb,var(--ac) 78%,transparent) 40%,color-mix(in srgb,var(--ac) 90%,#000 10%));
box-shadow:inset 0 1px 0 rgba(255,255,255,.5),inset 0 -8px 12px -8px rgba(0,0,0,.45),
0 0 10px -3px color-mix(in srgb,var(--ac) 55%,transparent);
transition:background .25s ease}
.dayCol .bars i::before{content:"";position:absolute;left:-70%;top:-4px;width:240%;height:8px;
border-radius:42% 58% 55% 45%/100% 100% 0 0;
background:linear-gradient(180deg,rgba(255,255,255,.5),rgba(255,255,255,.05));
animation:liqWave 3.6s ease-in-out infinite alternate}
.dayCol .bars i.u{border-color:color-mix(in srgb,var(--faint) 70%,#fff 15%);
background:linear-gradient(180deg,color-mix(in srgb,var(--faint) 55%,#fff 14%),
color-mix(in srgb,var(--faint) 82%,transparent) 45%,color-mix(in srgb,var(--faint) 92%,#000 8%));
box-shadow:inset 0 1px 0 rgba(255,255,255,.4),inset 0 -8px 12px -8px rgba(0,0,0,.4)}
.dayCol.sel .bars i{background:linear-gradient(180deg,color-mix(in srgb,var(--ac) 55%,#fff 8%),
color-mix(in srgb,var(--ac) 62%,#000) 45%,color-mix(in srgb,var(--ac) 42%,#000))}
.dayCol.sel .bars i.u{background:linear-gradient(180deg,color-mix(in srgb,var(--faint) 60%,#fff 6%),
color-mix(in srgb,var(--faint) 62%,#000) 45%,color-mix(in srgb,var(--faint) 42%,#000))}
.dayCol.sel small{color:var(--ac);font-weight:750}
.dayCol small{font-size:10.5px;color:var(--dim);font-weight:600;white-space:nowrap}
.dayCol.today small{color:var(--ac);font-weight:750}
.dayCol .dv{display:flex;flex-direction:column;align-items:center;gap:1px;max-width:100%;
font-size:9.5px;line-height:1.35;color:var(--dim);font-variant-numeric:tabular-nums;white-space:nowrap}
.dayCol.today .dv{color:var(--tx2)}
@media (max-width:480px){.logRow{grid-template-columns:66px 44px 1fr;gap:7px;padding:4px 11px}}
@media (prefers-reduced-motion:reduce){*,*::before,*::after{animation-duration:.01ms!important;transition-duration:.01ms!important}}

/* ================================================================
   Liquid Glass theme layer (Apple iOS 26 style): frosted translucent
   surfaces over an ambient accent-tinted gradient mesh, specular top
   highlight, bright hairlines, spring motion. Theme/animation only —
   layout, icons and positions unchanged. Accent still drives colour.
   ================================================================ */
body[data-t="dark"]{--bg:#05060a;--s1:rgba(30,32,42,.52);--s2:rgba(255,255,255,.07);
--s3:rgba(255,255,255,.12);--ln:rgba(255,255,255,.13);--ln2:rgba(255,255,255,.22);
--ln3:rgba(255,255,255,.38);--tx:#ffffff;--tx2:#ececf2;--mu:#bcbcc8;--dim:#a2a2b0;
--faint:#6d6d7c;--sunk:rgba(255,255,255,.07);--field:rgba(10,11,18,.45);
--glass:rgba(30,32,42,.52);--glass2:rgba(255,255,255,.09);
--spec:inset 0 1px 0 rgba(255,255,255,.28),inset 0 -1px 0 rgba(255,255,255,.05),inset 1px 0 0 rgba(255,255,255,.06);
--gshadow:0 20px 48px -20px rgba(0,0,0,.8),0 4px 16px -6px rgba(0,0,0,.55);
--lift:0 26px 60px -22px rgba(0,0,0,.85),0 6px 20px -8px rgba(0,0,0,.6)}
body[data-t="light"]{--bg:#e9edf6;--s1:rgba(255,255,255,.52);--s2:rgba(255,255,255,.42);
--s3:rgba(255,255,255,.68);--ln:rgba(255,255,255,.65);--ln2:rgba(120,130,160,.28);
--ln3:rgba(90,100,130,.45);--tx:#0b0d16;--tx2:#23263a;--mu:#4c5069;--dim:#5d6178;
--faint:#9aa0b5;--sunk:rgba(255,255,255,.38);--field:rgba(255,255,255,.5);
--glass:rgba(255,255,255,.52);--glass2:rgba(255,255,255,.5);
--spec:inset 0 1px 0 rgba(255,255,255,.85),inset 0 -1px 0 rgba(255,255,255,.35);
--gshadow:0 20px 44px -20px rgba(70,85,140,.35),0 4px 14px -6px rgba(70,85,140,.22);
--lift:0 26px 56px -22px rgba(70,85,140,.42),0 6px 18px -8px rgba(70,85,140,.28)}
/* ambient mesh the glass refracts */
body::before{content:"";position:fixed;inset:-22%;z-index:0;pointer-events:none;
background:
 radial-gradient(42% 34% at 18% 8%,color-mix(in srgb,var(--ac) 42%,transparent),transparent 70%),
 radial-gradient(38% 30% at 86% 16%,color-mix(in srgb,var(--ac) 26%,transparent),transparent 70%),
 radial-gradient(46% 38% at 78% 88%,rgba(88,110,255,.30),transparent 72%),
 radial-gradient(40% 32% at 10% 92%,rgba(255,110,180,.20),transparent 72%);
animation:lg-drift 26s ease-in-out infinite alternate}
body[data-t="light"]::before{background:
 radial-gradient(42% 34% at 18% 8%,color-mix(in srgb,var(--ac) 30%,transparent),transparent 70%),
 radial-gradient(38% 30% at 86% 16%,rgba(120,170,255,.34),transparent 70%),
 radial-gradient(46% 38% at 78% 88%,rgba(170,140,255,.30),transparent 72%),
 radial-gradient(40% 32% at 10% 92%,rgba(255,170,200,.34),transparent 72%)}
@keyframes lg-drift{from{transform:translate3d(-1.5%,-1%,0) scale(1)}
to{transform:translate3d(1.5%,1.2%,0) scale(1.06)}}
body{background:var(--bg)}
/* frosted surfaces */
.stickH,.dock,.RZ,.tk,.card,.mcard,.actGrid,dialog,.cwMenu,.menu,
#toast,#login,.empty,.optCard,.metCard,.termWin,.hcCard,.hcBanner{
 -webkit-backdrop-filter:blur(22px) saturate(175%);backdrop-filter:blur(22px) saturate(175%)}
.card,.tk,.mcard,.actGrid,.RZ,.empty{box-shadow:var(--spec),var(--gshadow)}
.tk,.mcard,.actGrid,.RZ{border-radius:28px}
.card{border-radius:28px}
.mfoot{background:rgba(255,255,255,.04);border-top:1px solid var(--ln)}
body[data-t="light"] .mfoot{background:rgba(255,255,255,.3)}
.RZ .t4{background:var(--glass)}
.actCard:hover{background:var(--glass2)}
.actCard .aic,.card .cc,.dh .cc{
background:var(--glass2);box-shadow:var(--spec)}
/* header: floating glass bar */
.stickH{background:color-mix(in srgb,var(--bg) 42%,transparent);
border-bottom:1px solid var(--ln);box-shadow:inset 0 1px 0 rgba(255,255,255,.16)}
.HH{border-bottom:0}
.HH .mk,#login .mk{border-radius:11px;box-shadow:var(--spec),0 8px 20px -8px color-mix(in srgb,var(--ac) 75%,transparent)}
/* dock: floating glass pill + sliding highlight */
.dockZ{position:relative;z-index:5}
.dock{position:relative;border-radius:999px;padding:5px;gap:2px;background:var(--glass);
border:1px solid var(--ln2);box-shadow:var(--spec),var(--gshadow)}
.dock .dockInd{position:absolute;top:5px;left:0;height:calc(100% - 10px);width:60px;
border-radius:999px;background:linear-gradient(180deg,color-mix(in srgb,var(--tx) 96%,transparent),color-mix(in srgb,var(--tx) 84%,transparent));
box-shadow:inset 0 1px 0 rgba(255,255,255,.65),0 8px 20px -8px rgba(0,0,0,.55);
transition:transform .5s var(--spring),width .5s var(--spring);pointer-events:none}
.dock button{position:relative;z-index:1;border-radius:999px;padding:9px 10px;
transition:color .3s ease,transform .35s var(--spring)}
.dock button.on{background:transparent;color:var(--bg)}
.dock button:active{transform:scale(.94)}
.dock button.on .n{background:color-mix(in srgb,var(--bg) 18%,transparent);color:var(--bg)}
/* dock: compact centered pill (BackPack-style), never stretched full width.
   Wide/low-zoom: every item icon+label at natural width, tight gaps.
   Phone: icon-only inactive + active label, even items capped at 420px. */
.dock{width:fit-content;max-width:calc(100vw - 24px);margin:0 auto;gap:4px}
.dock button{flex:0 1 auto;padding:9px 14px}
@media (min-width:640px){
.dock button:not(.on) span:not(.n){position:static;width:auto;height:auto;
overflow:visible;clip-path:none}
.dock button:not(.on) .n{display:inline-block}
body[data-t="light"] .dock button:not(.on) .n{background:rgba(28,36,68,.1);color:#333856}}
@media (max-width:639px){
.dock{width:min(420px,calc(100vw - 24px))}
.dock button{flex:1;padding:9px 10px}}
/* buttons / chips / inputs: glass pills, spring press */
button{border-radius:999px;background:var(--glass2);box-shadow:var(--spec);
transition:background .25s ease,color .25s ease,border-color .25s ease,transform .35s var(--spring),box-shadow .25s ease}
button:hover{background:var(--s3)}
button:active{transform:scale(.96)}
@media (hover:hover){button:hover{transform:translateY(-1px)}
button.primary:hover{transform:translateY(-1px)}}
button.primary,.sech2 .sb.primary,#login .go{
background:linear-gradient(180deg,color-mix(in srgb,var(--ac) 88%,#fff),var(--ac));
box-shadow:var(--spec),0 12px 26px -12px color-mix(in srgb,var(--ac) 85%,transparent)}
.sech2 .sb{border-radius:999px;background:var(--glass2);box-shadow:var(--spec)}
.sech2 .cnt,.chip,.tk-chip,.warnpill,.termPill,.statePill,.cwBtn{
border-radius:999px;background:var(--glass2);box-shadow:var(--spec)}
input,textarea{border-radius:16px;background:var(--field);
box-shadow:inset 0 1px 0 rgba(255,255,255,.12)}
#login input{border-radius:16px}
#login .go{border-radius:999px}
pre{border-radius:18px;background:var(--field)}
.mfoot .icBtn{border-radius:999px}
.copyBtn{border-radius:999px;background:var(--glass);box-shadow:var(--spec),var(--gshadow);
-webkit-backdrop-filter:blur(16px) saturate(170%);backdrop-filter:blur(16px) saturate(170%)}
.themeSeg{display:flex;margin-top:12px}
.themeSeg button{flex:1;font-size:13px;font-weight:600;padding:9px 0}
/* segmented controls: recessed track, distinct sliding thumb, no segment borders */
.themeSeg,.logSeg{position:relative;display:flex;gap:0;border-radius:999px;padding:3px;
overflow:hidden;isolation:isolate;
background:rgba(0,0,0,.42);border:1px solid var(--ln);
box-shadow:inset 0 2px 6px rgba(0,0,0,.5),inset 0 -1px 0 rgba(255,255,255,.05)}
.themeSeg::before,.logSeg::before{content:"";position:absolute;top:3px;bottom:3px;left:3px;
border-radius:999px;background:linear-gradient(180deg,#45454d,#33333a);
border:1px solid rgba(255,255,255,.18);box-sizing:border-box;
box-shadow:inset 0 1px 0 rgba(255,255,255,.24),0 2px 6px -2px rgba(0,0,0,.55);
transition:transform .45s var(--spring);will-change:transform}
.themeSeg::before{width:calc((100% - 6px)/2)}
.themeSeg:has(button:nth-child(2).on)::before{transform:translateX(100%)}
.logSeg::before{width:calc((100% - 6px)/3)}
.logSeg:has(button:nth-child(2).on)::before{transform:translateX(100%)}
.logSeg:has(button:nth-child(3).on)::before{transform:translateX(200%)}
.themeSeg button,.logSeg button{position:relative;z-index:1;flex:1;border:0!important;
background:transparent!important;box-shadow:none!important;border-radius:999px;
color:var(--mu);cursor:pointer;text-align:center;transition:color .3s ease}
.themeSeg button:hover,.logSeg button:hover{background:transparent!important;color:var(--tx2)}
.themeSeg button.on,.logSeg button.on{background:transparent!important;box-shadow:none!important;
color:#fff;font-weight:700}
/* accent color circles */
.accentLbl{margin:16px 0 9px;font-size:12px;font-weight:600;color:var(--mu)}
.accentRow{display:flex;gap:12px;flex-wrap:wrap}
.accentDot{width:38px;height:38px;flex:none;border-radius:50%;border:0;padding:0;cursor:pointer;
display:grid;place-items:center;color:#fff;background:var(--dot);
box-shadow:var(--spec),inset 0 -6px 12px rgba(0,0,0,.18),0 6px 14px -6px var(--dot);
transition:transform .35s var(--spring),box-shadow .25s ease}
.accentDot svg{width:17px;height:17px;fill:none;stroke:#fff;stroke-width:2.6;
stroke-linecap:round;stroke-linejoin:round;opacity:0;transform:scale(.5);
transition:opacity .2s ease,transform .35s var(--spring);
filter:drop-shadow(0 1px 2px rgba(0,0,0,.35))}
.accentDot:hover{transform:scale(1.1)}
.accentDot:active{transform:scale(.93)}
.accentDot.on{outline:2.5px solid var(--dot);outline-offset:2.5px}
.accentDot.on svg{opacity:1;transform:scale(1)}
body[data-t="light"] .accentDot{background:var(--dot);border:0;color:#fff}
body[data-t="light"] .accentDot:hover{background:var(--dot)}
@media (prefers-reduced-motion:reduce){.accentDot,.accentDot svg{transition:none}}
/* dialogs / menus / toast / login */
dialog{border-radius:32px;background:var(--glass);border:1px solid var(--ln2);
box-shadow:var(--spec),var(--lift)}
dialog::backdrop{background:rgba(4,5,10,.42);
-webkit-backdrop-filter:blur(7px) saturate(150%);backdrop-filter:blur(7px) saturate(150%)}
body[data-t="light"] dialog::backdrop{background:rgba(40,48,80,.28)}
dialog[open]{animation:lg-dlg .5s var(--spring) backwards}
@keyframes lg-dlg{from{opacity:0;transform:translateY(16px) scale(.92);filter:blur(9px)}
to{opacity:1;transform:none;filter:blur(0)}}
.dh{background:transparent;border-radius:32px 32px 0 0}
.dh .x{border-radius:999px;background:var(--glass2);box-shadow:var(--spec)}
.dlgFoot{background:transparent}
.cwMenu,.menu{border-radius:24px;background:var(--glass);
border:1px solid var(--ln2);box-shadow:var(--spec),var(--lift)}
.cwMenu,.menu.portal{animation:lg-pop .42s var(--spring) both}
@keyframes lg-pop{from{opacity:0;transform:scale(.88) translateY(-5px);filter:blur(5px)}
to{opacity:1;transform:none;filter:blur(0)}}
.cwMenu button,.menu button{border-radius:14px}
#toast{border-radius:20px;background:var(--glass);border:1px solid var(--ln2);
box-shadow:var(--spec),var(--lift);padding:13px 16px 16px;
transition:opacity .3s ease,transform .5s var(--spring)}
#toast .life{left:18px;right:18px}
#login{border-radius:32px;background:var(--glass);border:1px solid var(--ln2);
box-shadow:var(--spec),var(--lift);animation:lg-dlg .6s var(--spring) both}
#login .mk{border-radius:16px}
/* logged out: standalone login only — no header/strip/dock/app shell */
body.logged-out .stickH,body.logged-out #strip,body.logged-out .dockZ{display:none!important}
body.logged-out .inner2{padding-bottom:0}
body.logged-out #app{min-height:100dvh;display:grid;place-items:center;
padding:max(16px,env(safe-area-inset-top)) 0 max(16px,env(safe-area-inset-bottom))}
body.logged-out #login{margin:0;width:min(380px,100%)}
/* section entrance: staggered glass cards (once per render, not per poll) */
@keyframes lg-in{from{opacity:0;transform:translateY(14px) scale(.985);filter:blur(6px)}
to{opacity:1;transform:none;filter:blur(0)}}
.card,.tk,.mcard,.actGrid,.sech2,.sectitle,.warnpill,.empty,.hcCard{
animation:lg-in .55s var(--spring-soft) both}
.grid .card:nth-child(2),.grid3 .mcard:nth-child(2){animation-delay:45ms}
.grid .card:nth-child(3),.grid3 .mcard:nth-child(3){animation-delay:90ms}
.grid .card:nth-child(4),.grid3 .mcard:nth-child(4){animation-delay:135ms}
.grid .card:nth-child(5),.grid3 .mcard:nth-child(5){animation-delay:180ms}
.grid .card:nth-child(6),.grid3 .mcard:nth-child(6){animation-delay:225ms}
.grid .card:nth-child(n+7),.grid3 .mcard:nth-child(n+7){animation-delay:270ms}
.card{transition:border-color .3s ease,box-shadow .35s ease,transform .4s var(--spring)}
@media (hover:hover){.card:hover{transform:translateY(-2px);
box-shadow:var(--spec),0 28px 56px -22px rgba(0,0,0,.75)}}
/* terminal: glass frame, opaque screen for readability */
.termWin{border-radius:24px;background:var(--glass);box-shadow:var(--spec),var(--gshadow)}
.termBar,.termKeys{background:transparent}
.termBody{background:#07080d}
.termClosed{background:#07080d}
.termKeys button,.termBtn{border-radius:999px}
.logList,.metChart,.dayBars,.diag{border-radius:20px}
.metCard,.optCard{border-radius:20px;background:var(--glass2);box-shadow:var(--spec)}
/* fallback where backdrop-filter is unavailable: near-opaque surfaces */
@supports not ((-webkit-backdrop-filter:blur(1px)) or (backdrop-filter:blur(1px))){
 body[data-t="dark"]{--s1:rgba(24,26,36,.96);--glass:rgba(24,26,36,.96);--glass2:rgba(255,255,255,.1)}
 body[data-t="light"]{--s1:rgba(255,255,255,.94);--glass:rgba(255,255,255,.94);--glass2:rgba(255,255,255,.8)}}
@media (prefers-reduced-motion:reduce){
 body::before{animation:none}
 .card,.tk,.mcard,.actGrid,.sech2,.sectitle,.warnpill,.empty,
 dialog[open],.cwMenu,.menu.portal,#login{animation:none!important;filter:none!important}
 .dock .dockInd,.themeSeg::before,.logSeg::before{transition:none!important}
 button:active,.dock button:active{transform:none}}
/* ================================================================
   Light theme contrast pass: visible controls on white glass,
   deeper pastel backdrop, stronger hairlines/shadows. Dark untouched.
   ================================================================ */
body[data-t="light"]{--bg:#dbe1ef;--s1:rgba(255,255,255,.66);--s2:rgba(255,255,255,.55);
--s3:rgba(255,255,255,.85);--ln:rgba(28,36,68,.16);--ln2:rgba(28,36,68,.28);
--ln3:rgba(28,36,68,.48);--tx:#0a0c16;--tx2:#1d2136;--mu:#3d425c;--dim:#4d526e;
--faint:#7c82a0;--sunk:rgba(28,36,68,.07);--field:rgba(255,255,255,.92);
--glass:rgba(255,255,255,.66);--glass2:rgba(255,255,255,.72);
--gshadow:0 18px 40px -18px rgba(52,64,110,.38),0 3px 12px -4px rgba(52,64,110,.25);
--lift:0 26px 54px -20px rgba(52,64,110,.45),0 6px 18px -6px rgba(52,64,110,.3)}
body[data-t="light"] .card,body[data-t="light"] .tk,body[data-t="light"] .mcard,
body[data-t="light"] .actGrid,body[data-t="light"] .RZ,body[data-t="light"] .empty,
body[data-t="light"] .hcCard,body[data-t="light"] .metCard,body[data-t="light"] .optCard{
border-color:var(--ln2)}
body[data-t="light"] .stickH{background:rgba(226,232,246,.55);border-bottom-color:var(--ln2);
box-shadow:inset 0 1px 0 rgba(255,255,255,.7),0 6px 20px -12px rgba(52,64,110,.35)}
/* buttons: light-gray fill + border + shadow so they read on white cards */
body[data-t="light"] button{background:linear-gradient(180deg,#ffffff,#e7ebf5);
border:1px solid var(--ln2);color:var(--tx2);
box-shadow:inset 0 1px 0 #fff,0 2px 7px -3px rgba(52,64,110,.35)}
body[data-t="light"] button:hover{background:linear-gradient(180deg,#ffffff,#dde3f1);color:var(--tx);border-color:var(--ln3)}
body[data-t="light"] button.primary,body[data-t="light"] .sech2 .sb.primary,
body[data-t="light"] #login .go{border-color:transparent;color:var(--ac-on)}
body[data-t="light"] button.danger{color:var(--er)}
/* keep transparent contexts transparent */
body[data-t="light"] .dock button,body[data-t="light"] .menu button,
body[data-t="light"] .cwMenu button,body[data-t="light"] .themeSeg button,
body[data-t="light"] .logSeg button,body[data-t="light"] .actCard,
body[data-t="light"] .tk-bars .bar,body[data-t="light"] .dayCol{
background:transparent;border-color:transparent;box-shadow:none}
body[data-t="light"] .menu button:hover,body[data-t="light"] .cwMenu button:hover{
background:rgba(28,36,68,.07)}
body[data-t="light"] .actCard:hover{background:rgba(255,255,255,.55)}
body[data-t="light"] .actCard .aic,body[data-t="light"] .card .cc,
body[data-t="light"] .dh .cc,body[data-t="light"] .hcHead .cc{
background:rgba(255,255,255,.85);border:1px solid var(--ln2);color:var(--tx2);
box-shadow:0 2px 7px -3px rgba(52,64,110,.3)}
/* inputs: white field, visible border, inner shadow */
body[data-t="light"] input,body[data-t="light"] textarea{
background:rgba(255,255,255,.94);border:1px solid var(--ln2);color:var(--tx);
box-shadow:inset 0 1px 3px rgba(52,64,110,.14)}
body[data-t="light"] input::placeholder,body[data-t="light"] textarea::placeholder{color:var(--faint)}
body[data-t="light"] #login input::placeholder{color:var(--faint)}
body[data-t="light"] label{color:var(--mu)}
/* dock: darker inactive icons, defined pill */
body[data-t="light"] .dock{background:rgba(255,255,255,.72);border-color:var(--ln2);
box-shadow:inset 0 1px 0 #fff,0 14px 34px -14px rgba(52,64,110,.45)}
body[data-t="light"] .dock button{color:#333856}
body[data-t="light"] .dock button:hover{color:var(--tx)}
body[data-t="light"] .dock button.on{color:#f4f6fc}
body[data-t="light"] .dock .n{background:rgba(255,255,255,.22);color:#f4f6fc}
/* segmented: darker track, thumb with border+shadow */
body[data-t="light"] .themeSeg,body[data-t="light"] .logSeg{
background:rgba(28,36,68,.12);border:1px solid rgba(28,36,68,.08);
box-shadow:inset 0 1px 4px rgba(52,64,110,.22)}
body[data-t="light"] .themeSeg::before,body[data-t="light"] .logSeg::before{
background:linear-gradient(180deg,#ffffff,#eef1f8);border:1px solid transparent;
box-shadow:inset 0 1px 0 #fff,0 2px 6px -2px rgba(52,64,110,.4)}
body[data-t="light"] .themeSeg button,body[data-t="light"] .logSeg button{color:var(--mu)}
body[data-t="light"] .themeSeg button.on,body[data-t="light"] .logSeg button.on{color:var(--tx)}
/* chips / pills / badges: visible borders */
body[data-t="light"] .chip,body[data-t="light"] .tk-chip,body[data-t="light"] 
body[data-t="light"] .warnpill,body[data-t="light"] .sech2 .cnt,body[data-t="light"] .cwBtn,
body[data-t="light"] .termPill,body[data-t="light"] .statePill{
background:rgba(255,255,255,.78);border:1px solid var(--ln2);color:var(--tx2);
box-shadow:0 2px 7px -4px rgba(52,64,110,.35)}
body[data-t="light"] .tk-split i.recv{background:#a7adc2}
body[data-t="light"] .card .mgrid{opacity:.09}
/* server strip history bars: lighter gray, accent last */
body[data-t="light"] .RZ .t4{background:rgba(255,255,255,.62)}
body[data-t="light"] .RZ .cols i{background:#98a0ba;opacity:.6}
body[data-t="light"] .RZ .cols i.now{background:var(--ac);opacity:1}
body[data-t="light"] .RZ .cols::before{background:repeating-linear-gradient(90deg,var(--ln2) 0 3px,transparent 3px 7px)}
/* dialogs / menus / toast / login / tooltip: more opaque glass */
body[data-t="light"] dialog,body[data-t="light"] .cwMenu,body[data-t="light"] .menu,
body[data-t="light"] #toast,body[data-t="light"] #login,body[data-t="light"] .dayTip{
background:rgba(250,251,254,.86);border:1px solid var(--ln2)}
body[data-t="light"] .dh .x{background:rgba(255,255,255,.85);border:1px solid var(--ln2);color:var(--tx2)}
body[data-t="light"] .mfoot{background:rgba(28,36,68,.05);border-top-color:var(--ln)}
body[data-t="light"] .copyBtn{background:rgba(255,255,255,.9);border:1px solid var(--ln2);color:var(--tx2)}
/* code blocks stay dark and readable in light mode */
body[data-t="light"] pre{background:#12141f;border:1px solid rgba(18,20,31,.85);color:#e8eaf4}
body[data-t="light"] .logList{background:rgba(255,255,255,.55);border:1px solid var(--ln)}
body[data-t="light"] .diag{background:rgba(255,255,255,.6);border:1px solid var(--ln)}
/* terminal window interior: always dark palette, both themes.
   The screen is black even in light mode, so every interior element
   (bar, closed state, key bar) uses dark-theme colors explicitly —
   never the page theme variables. */
body[data-t="light"] .termWin{border:1px solid rgba(18,20,31,.55)}
.termWin .termBar{background:#11131c;border-bottom:1px solid rgba(255,255,255,.08)}
.termWin .termBar .tt b{color:#f4f6fc}
.termWin .termBar .tt small{color:#8b90a3}
.termWin .termBar .lights i{background:#3a3f52}
.termWin.open .termBar .lights i:nth-child(1){background:#ff5f57}
.termWin.open .termBar .lights i:nth-child(2){background:#febc2e}
.termWin.open .termBar .lights i:nth-child(3){background:#28c840}
.termWin .termBar .led{background:#3a3f52}
.termWin .termBody,.termWin .termClosed{background:#07080d}
.termWin .termClosed{color:#fafafa}
.termWin .termClosed h3{color:#ffffff}
.termWin .termClosed p{color:#9aa0b4}
.termWin .termClosed .tic{background:rgba(255,255,255,.06);
border:1px solid rgba(255,255,255,.12);color:var(--ac);
box-shadow:inset 0 1px 0 rgba(255,255,255,.14)}
.termWin .termClosed .openShell{background:#ffffff;color:#0a0a0a;border-color:#ffffff}
.termWin .termClosed .openShell:hover{background:#eef0f6}
.termWin .termClosed .tfoot{color:#7d8398}
.termWin .termKeys{background:#11131c;border-top:1px solid rgba(255,255,255,.08)}
.termWin .termKeys button{background:linear-gradient(180deg,#232635,#1a1d29);
border:1px solid rgba(255,255,255,.1);color:#d7dae6}
.termWin .termKeys button:active{background:#2b2f42}
/* rows / dividers / misc */
body[data-t="light"] .kv,body[data-t="light"] .kv2,body[data-t="light"] .actCard,
body[data-t="light"] .dayTip .tot{border-color:var(--ln)}
body[data-t="light"] .sectitle .ln{background:var(--ln2)}
body[data-t="light"] .empty{border-color:var(--ln3)}
body[data-t="light"] ::-webkit-scrollbar{width:10px;height:10px}
body[data-t="light"] ::-webkit-scrollbar-thumb{background:rgba(28,36,68,.3);
border-radius:8px;border:2px solid transparent;background-clip:padding-box}
body[data-t="light"] ::-webkit-scrollbar-track{background:transparent}
body[data-t="light"] *{scrollbar-color:rgba(28,36,68,.35) transparent}
/* Manage grid: single column on phones, 2-col only on wider screens */
.grid3{grid-template-columns:repeat(auto-fill,minmax(min(322px,100%),1fr))}
@media (max-width:640px){.grid3{grid-template-columns:1fr}}
/* Primary CTA contrast (both themes, every accent): the light-theme
   generic button fill must never wash out Continue/Unlock/Add/Save.
   Accent background + --ac-on text, always. */
body button.primary,body .sech2 .sb.primary,body #login .go{
background:linear-gradient(180deg,color-mix(in srgb,var(--ac) 88%,#fff),var(--ac));
color:var(--ac-on);border-color:transparent;
box-shadow:var(--spec),0 12px 26px -12px color-mix(in srgb,var(--ac) 85%,transparent)}
body button.primary:hover,body .sech2 .sb.primary:hover,body #login .go:hover{
background:linear-gradient(180deg,color-mix(in srgb,var(--ac) 88%,#fff),var(--ac));
color:var(--ac-on);border-color:transparent;filter:brightness(1.08)}
/* Destructive confirm CTA (dialog/row, not menu rows): filled red. */
body .dlgFoot button.danger,body .row button.danger{
background:linear-gradient(180deg,color-mix(in srgb,var(--er) 88%,#fff),var(--er));
color:#fff;border-color:transparent}
body .dlgFoot button.danger:hover,body .row button.danger:hover{
background:linear-gradient(180deg,color-mix(in srgb,var(--er) 88%,#fff),var(--er));
color:#fff;border-color:transparent;filter:brightness(1.08)}
/* Disabled: visible muted gray fill + readable text, never washed
   white-on-white; no low opacity. */
body button:disabled,body button.primary:disabled,
body .sech2 .sb.primary:disabled,body #login .go:disabled,
body .dlgFoot button.danger:disabled,body .row button.danger:disabled{
opacity:1;background:color-mix(in srgb,var(--tx) 16%,var(--bg));
color:var(--mu);border-color:var(--ln2);box-shadow:none;filter:none;
transform:none;cursor:not-allowed}
body .menu button:disabled,body .cwMenu button:disabled{
background:transparent;border-color:transparent;color:var(--dim);box-shadow:none}
/* .conf upload: Liquid Glass dropzone (Add tunnel + Replace) */
.upZone{display:flex;align-items:center;gap:13px;padding:16px;border-radius:20px;
border:1.5px dashed color-mix(in srgb,var(--ac) 38%,var(--ln3));
background:var(--glass2);box-shadow:var(--spec);cursor:pointer;user-select:none;
-webkit-backdrop-filter:blur(18px) saturate(160%);backdrop-filter:blur(18px) saturate(160%);
transition:border-color .25s ease,background .25s ease,transform .35s var(--spring),box-shadow .25s ease}
.upZone:hover{border-color:color-mix(in srgb,var(--ac) 65%,transparent)}
.upZone:active{transform:scale(.99)}
.upZone:focus-visible{outline:2px solid var(--ac);outline-offset:2px}
.upZone input{display:none}
.upZone .upIc{width:44px;height:44px;border-radius:50%;flex:none;display:grid;place-items:center;
background:var(--ac-soft);color:var(--ac);box-shadow:var(--spec);
border:1px solid color-mix(in srgb,var(--ac) 30%,transparent)}
.upZone .upIc svg{width:21px;height:21px;stroke-width:1.8}
.upZone .upTx{flex:1;min-width:0}
.upZone .upTx b{display:block;font-size:14.5px;font-weight:620;color:var(--tx);
white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.upZone .upTx small{display:block;margin-top:2px;font-size:12.5px;color:var(--mu);
white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.upZone .upCheck{width:23px;height:23px;border-radius:50%;flex:none;display:grid;place-items:center;
background:var(--ac);color:var(--ac-on);box-shadow:0 6px 16px -6px color-mix(in srgb,var(--ac) 85%,transparent)}
.upZone .upCheck svg{width:13px;height:13px;stroke-width:2.6}
.upZone .upX{width:32px;height:32px;padding:0;border-radius:50%;flex:none;
display:grid;place-items:center;color:var(--mu)}
.upZone .upX svg{width:14px;height:14px;stroke-width:2}
.upZone.has{border-style:solid;border-color:color-mix(in srgb,var(--ac) 55%,transparent);
background:color-mix(in srgb,var(--ac) 9%,var(--glass2))}
.upZone.drag{border-style:solid;border-color:var(--ac);background:var(--ac-soft);
transform:scale(1.012);box-shadow:var(--spec),0 14px 32px -14px color-mix(in srgb,var(--ac) 80%,transparent)}
.upZone.err{border-style:solid;border-color:var(--er);
background:color-mix(in srgb,var(--er) 8%,var(--glass2))}
.upZone.err .upIc{background:color-mix(in srgb,var(--er) 14%,transparent);color:var(--er);
border-color:color-mix(in srgb,var(--er) 35%,transparent)}
.upErr{margin-top:8px;font-size:12.5px;line-height:1.45;color:var(--er)}
body[data-t="light"] .upZone{background:rgba(255,255,255,.55);border-color:color-mix(in srgb,var(--ac) 42%,var(--ln3))}
body[data-t="light"] .upZone.has{background:color-mix(in srgb,var(--ac) 10%,rgba(255,255,255,.6))}
body[data-t="light"] .upZone.drag{background:color-mix(in srgb,var(--ac) 14%,rgba(255,255,255,.65))}
body[data-t="light"] .upZone.err{background:color-mix(in srgb,var(--er) 7%,rgba(255,255,255,.6))}
body[data-t="light"] .upZone .upX{background:rgba(255,255,255,.85);border:1px solid var(--ln2)}
@media (prefers-reduced-motion:reduce){.upZone{transition:none}.upZone:active,.upZone.drag{transform:none}}

/* ================================================================
   Compact phone layout (<=480px, 100% zoom): the container-query
   rules above hid the header title (<=470px), subtitle (<=700px)
   and strip history bars (<=430px), and wrapped section-header
   buttons into tall ovals. This layer restores a compact,
   single-line phone layout. Desktop/wide rules untouched.
   ================================================================ */
@media (max-width:480px){
 .inner2{padding:0 12px 56px}
 /* header: logo + title + hostname/IP + logout, no clipping */
 .HH{gap:10px;padding:10px 2px}
 .HH .mk{width:34px;height:34px;border-radius:11px}
 .HH .who{display:block;flex:1;min-width:0}
 .HH .who b{font-size:15px;white-space:nowrap}
 .HH .who small{display:block;font-size:11px;white-space:nowrap;
  overflow:hidden;text-overflow:ellipsis}
 .HH .sp{display:none}
 .HH .ic2{width:36px;height:36px;border-radius:999px}
 .sectitle{margin:16px 0 9px}
 /* server strip: bars visible, value+label one line, subtext fits */
 .RZ{border-radius:22px}
 .RZ .t4{padding:11px 12px 10px;gap:7px}
 .RZ .head6{gap:6px;flex-wrap:nowrap;white-space:nowrap}
 .RZ .v{font-size:20px}
 .RZ .v em{font-size:10.5px}
 .RZ .k{font-size:10.5px;white-space:nowrap}
 .RZ .cols{display:flex;height:34px;min-height:34px;gap:1.5px}
 .RZ .cols::before{bottom:26px}
 .RZ .cols i{min-height:2px}
 .RZ .s{font-size:10.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
 /* dock: normal height pill, never tall ovals */
 .dockZ{padding:12px 0 4px}
 .dock{width:min(420px,calc(100vw - 24px));padding:4px;gap:3px}
 .dock button{flex:1;height:40px;padding:0 8px;font-size:12.5px;
  white-space:nowrap;line-height:1}
 .dock svg{width:16px;height:16px}
 /* section headers: one line, buttons shrink, text never wraps */
 .sech2{flex-wrap:nowrap;gap:6px;margin:18px 0 11px}
 .sech2 h2{font-size:16px;white-space:nowrap;flex:none}
 .sech2 .cnt{font-size:11px;padding:2px 7px;flex:none}
 .sech2 .sp{flex:1;min-width:0}
 .sech2 .sb{flex:none;height:36px;padding:0 10px;font-size:11.5px;
  white-space:nowrap;line-height:1;display:inline-flex;align-items:center;
  justify-content:center}
 /* terminal header: title + pill + tools on one line */
 .termHead{flex-wrap:nowrap;gap:6px}
 .termPill{font-size:10.5px;padding:3px 8px;white-space:nowrap;flex:none}
 .termTools{flex-wrap:nowrap;gap:5px;flex:none}
 .termBtn{min-width:33px;height:34px;padding:0 8px;font-size:12px;white-space:nowrap}
 .termBtn.newShell span{display:none}
 /* tunnel card: compact, chips one row, headline sane, route truncates */
 .card{border-radius:24px;min-height:0}
 .card .inner{padding:15px 16px 13px}
 .card h3{font-size:14.5px}
 .card .cap2{font-size:11px}
 .chips{flex-wrap:nowrap;gap:5px;margin-top:11px;overflow:hidden}
 .chip{font-size:10px;padding:4px 8px;white-space:nowrap;flex:none}
 .cwWrap{margin-left:auto;flex:none}
 .cwBtn{height:28px;padding:0 10px;font-size:11px;white-space:nowrap}
 .headline{height:44px;margin-top:10px;font-size:38px}
 .headline em{font-size:13px}
 .hcap{font-size:11px}
 .route{font-size:10.5px;gap:6px;min-width:0}
 .route>*{min-width:0;overflow:hidden;text-overflow:ellipsis}
 canvas.spark{height:54px}
 .mfoot{padding:8px 16px;min-height:0;flex-wrap:nowrap}
 .mfoot .tot{font-size:11px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
 .mfoot .icBtn{width:34px;height:34px}
 /* overview / manage compact */
 .tk{padding:16px 16px 13px;border-radius:24px}
 .tk-num{font-size:36px}
 .mcard{padding:15px;border-radius:22px}
 .row button{height:36px;padding:0 13px;font-size:12px;white-space:nowrap;
  display:inline-flex;align-items:center}
 .actCard{padding:14px;gap:10px;min-height:64px}
 button{white-space:nowrap}
 .actCard,.dayCol,.tk-bars .bar,.menu button,.cwMenu button{white-space:normal}
}
@media (max-width:380px){
 .sech2{gap:5px}
 .sech2 h2{font-size:15px}
 .sech2 .sb{padding:0 8px;font-size:11px}
 .RZ .v{font-size:18px}
 .headline{font-size:34px;height:40px}
}
/* dock: fixed floating bottom navigation (design/function unchanged).
   .dockZ lives outside .panel (a CSS container) so fixed anchors to the
   viewport, not the container. Above content, below menus/toast/dialogs. */
.dockZ{position:fixed;left:0;right:0;z-index:90;
 bottom:calc(12px + env(safe-area-inset-bottom,0px));
 display:flex;justify-content:center;padding:0 12px;pointer-events:none}
.dock{pointer-events:auto}
.dockZ[hidden]{display:none!important}
.inner2{padding-bottom:calc(104px + env(safe-area-inset-bottom,0px))}
#toast{bottom:calc(84px + env(safe-area-inset-bottom,0px))}
@media (max-width:480px){.dockZ{padding:0 12px}}
@media (hover:none) and (pointer:coarse){
 input,textarea,#login input{font-size:16px}
}
/* audit: mobile wrap, safe-area, 44px touch hit areas */
.stickH{padding-top:env(safe-area-inset-top,0px)}
@media (max-width:430px){
 .sech2{flex-wrap:wrap}
 .sech2 .sp{display:none}
 .sech2 h2{flex:1}
 .sech2 .sb{flex:1;text-align:center}
 .chips{flex-wrap:wrap;overflow:visible}
 .termHead{flex-wrap:wrap}
 .termTools{flex-wrap:wrap}
}
@media (hover:none) and (pointer:coarse){
 button,.dock button,.menu button,.cwMenu button{min-height:44px}
 .mfoot .icBtn,.HH .ic2{width:44px;height:44px;min-width:44px}
 .cwBtn{min-height:44px}
 .termBtn{min-width:44px;height:44px}
 .accentDot{width:44px;height:44px}
 .upZone .upX{width:44px;height:44px}
 .dh .x{min-width:44px;min-height:44px}
}
</style></head>
<body data-t="dark" data-accent="signal" class="logged-out">
<script>try{var _th=localStorage.getItem("wgm_theme");
document.body.dataset.t=["dark","light"].indexOf(_th)>=0?_th:"dark";
var _ac=localStorage.getItem("wgm_accent");
document.body.dataset.accent=["signal","azure","violet","ember","crimson","pink"].indexOf(_ac)>=0?_ac:"signal";}catch(e){}</script>
<div class="panel"><div class="inner2">
<div class="stickH" id="stickH" hidden><div class="hz"><header class="HH">
  <div class="mk"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M8 6V5a4 4 0 018 0v1"/><path d="M5 8h14a2 2 0 012 2v8a3 3 0 01-3 3H6a3 3 0 01-3-3v-8a2 2 0 012-2z"/><path d="M9 12h6"/></svg></div>
  <div class="who"><b>Outbound</b><small id="hdrSub">WireGuard panel</small></div>
  <span class="sp"></span>
  <button class="ic2" id="logoutBtn" title="Log out" aria-label="Log out" hidden>
    <svg viewBox="0 0 24 24"><path d="M9 21H5a2 2 0 01-2-2V5a2 2 0 012-2h4"/><path d="M16 17l5-5-5-5"/><path d="M21 12H9"/></svg>
  </button>
</header></div></div>
<div id="strip" hidden></div>
<main id="app"></main>
</div></div>
<div class="dockZ" id="dockZ" hidden><nav class="dock" id="dock" role="tablist" aria-label="Sections"></nav></div>
<div id="toast" role="status" aria-live="polite"><span class="ic" id="toastIc"></span><span class="tx" id="toastTx"></span><span class="life"><i></i></span></div>
<dialog id="dlg" aria-labelledby="dlgTitle"><div id="dlgBody"></div></dialog>
<script>
"use strict";
const BASE = location.pathname.replace(/\/?$/, "/");
let CSRF = "", DATA = null, SECTION = "overview", HIST = {}, PINGS = {}, BUSY = false;
let AUTHED = false, LOGIN_SHOWN = false, STATUS_TIMER = null, POLLING_PAUSED = false;
let CHART_WIN = {};   // tunnel -> {win, data, fetched}  (Chart window menu)
let OV_DAY_SEL = null;   // selected Overview daily bar (day_start) or null
const CW_OPTS = [["live","Live","Live"],["24h","Past 24 hours","24 hours"],
  ["7d","Past 7 days","7 days"],["30d","Past 30 days","30 days"]];
const cwOf = n => CHART_WIN[n] || (CHART_WIN[n] = {win:"live", data:null, fetched:0, seq:0});
const cwLabel = w => (CW_OPTS.find(o=>o[0]===w)||CW_OPTS[0])[2];
/* 7d/30d stay grayed out until collected history actually spans past
   24h / 7d — before that they show the exact same line as 24h.
   Live + 24h are always available. Span is strictly per tunnel: a new
   tunnel starts collecting from zero and must not unlock 7d/30d from
   another tunnel's (global) history. */
function cwSpan(t){
  const first=t && t.history_first_sample;
  return first ? Math.max(0, nowS()-first) : 0; }
function cwEnabled(w,t){
  if(w==="7d") return cwSpan(t)>86400;
  if(w==="30d") return cwSpan(t)>7*86400;
  return true; }
function cwCollectLabel(t){
  const age=cwSpan(t);
  const dur=age<3600 ? Math.max(1,Math.round(age/60))+"m"
    : age<172800 ? Math.floor(age/3600)+"h "+Math.floor(age%3600/60)+"m"
    : Math.floor(age/86400)+"d "+Math.floor(age%86400/3600)+"h";
  return "collecting · "+dur+" so far"; }
function cwEnsure(t){
  // Selected window not (or no longer) available -> fall back to 24h.
  const cw=cwOf(t.name);
  if(cwEnabled(cw.win,t)) return false;
  cw.win="24h"; cw.data=null; cw.fetched=0; cw.seq=(cw.seq||0)+1; return true; }
function cwMenuHtml(t){
  return CW_OPTS.map(([w,lbl])=>{
    const en=cwEnabled(w,t), on=cwOf(t.name).win===w;
    return `<button data-cw-opt="${w}" data-n="${esc(t.name)}"
      role="menuitemradio" aria-checked="${on}" ${en?"":"disabled"}
      class="${on?"on":""}"><span class="cwLbl">${lbl}${
      en?"":`<span class="cwSub">${cwCollectLabel(t)}</span>`}</span>
      <span class="sel"></span></button>`; }).join(""); }
let RENDERED_SECTION = null, TUNNEL_SIG = null, REFRESHING = false;
let SERVER_OFFSET = 0;   // server_now - client clock (seconds)
const nowS = () => Math.floor(Date.now()/1000) + SERVER_OFFSET;
let DLG_GEN = 0, DLG_OPENER = null;
let SYS_HIST = {cpu:[], ram:[], disk:[], swap:[], rx:[], tx:[]};
let TERM = {open:false, offset:0, poll:null, phase:"idle",
  lines:[[]], row:0, col:0, style:{}, saved:null, pending:"", cols:0,
  wrapPending:false, composing:false, lastBefore:null, lastSpecial:null,
  pollBusy:false, pollAgain:false, sendBuf:"", sendTimer:null,
  lastCols:0, lastRows:0, resizeTimer:null, ro:null,
  fakeFull:false, hadFocus:false,
  font:(()=>{try{return Math.min(20,Math.max(10,parseInt(localStorage.getItem("wgm_term_font")||"13",10)||13))}catch(e){return 13}})(),
  sendChain:Promise.resolve()};
const TERM_FULL_SVG='<svg viewBox="0 0 24 24"><path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5"/></svg>';
const TERM_EXIT_FULL_SVG='<svg viewBox="0 0 24 24"><path d="M9 4v5H4M15 4v5h5M9 20v-5H4M15 20v-5h5"/></svg>';
const $ = s => document.querySelector(s);
/* Fullscreen toolbar button reflects state: expand corners when
   windowed, shrink corners (exit) in real or CSS fake-fullscreen. */
function syncTermFullBtn(){
  const btn=$("#termFull"); if(!btn) return;
  const on=!!(TERM.fakeFull || document.fullscreenElement);
  if(btn.dataset.full===(on?"1":"0")) return;
  btn.dataset.full=on?"1":"0";
  btn.innerHTML=on?TERM_EXIT_FULL_SVG:TERM_FULL_SVG;
  btn.title=on?"Exit full screen":"Full screen";
  btn.setAttribute("aria-label",on?"Exit full screen":"Full screen");
}
const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const num = v => { const n=Number(v); return Number.isFinite(n)?n:0; };
function bytes(b){ b=num(b); if(b<=0) return "0 B"; const u=["B","KB","MB","GB","TB"]; let i=0;
  while(b>=1024 && i<4){ b/=1024; i++; } return (i? b.toFixed(1):Math.round(b)) + " " + u[i]; }
function bytesShort(b){ b=num(b); if(b<=0) return "0"; const u=["B","K","M","G","T"]; let i=0;
  while(b>=1024 && i<4){ b/=1024; i++; }
  return (i? String(Math.round(b*10)/10).replace(/\.0$/,"") : Math.round(b)) + u[i]; }
function gib(b){ b=num(b); return (b/1073741824).toFixed(b>=10737418240?0:1)+" GiB"; }
function mbps(bytesPerSec){ const v=num(bytesPerSec)*8/1e6;
  return v>=100?v.toFixed(0):v>=10?v.toFixed(1):v.toFixed(2); }
function age(s){ if(s==null || !Number.isFinite(Number(s))) return "never"; s=Math.max(0,Number(s));
  if(s<60) return s+"s ago";
  if(s<3600) return Math.floor(s/60)+"m ago"; return Math.floor(s/3600)+"h ago"; }
function fmtUptime(s){ s=Math.max(0,Math.floor(num(s)));
  const d=Math.floor(s/86400), h=Math.floor(s%86400/3600),
        m=Math.floor(s%3600/60);
  return d? `${d}d ${h}h ${m}m` : h? `${h}h ${m}m` : `${m}m`; }
function locationText(s){
  let country="";
  if(s.location_country){ try{
    country=new Intl.DisplayNames(["en"],{type:"region"})
      .of(s.location_country)||""; }catch(e){ country=s.location_country; } }
  const parts=[s.location_city,country].filter(Boolean);
  return parts.length?parts.join(", "):"—"; }
function dayLabel(ts){ const d=new Date(ts*1000);
  return d.toLocaleDateString("en-GB",{weekday:"short"})+" "+d.getDate(); }
function padDaily(daily){
  // Always 7 slots: last 7 calendar days ending today. Days before
  // history collection started stay empty (baseline + muted label),
  // so a single first day is one slot on the right, not a full-width block.
  const byDay={};
  (daily||[]).forEach(d=>{ const dt=new Date(d.day_start*1000);
    byDay[dt.getFullYear()+"-"+dt.getMonth()+"-"+dt.getDate()]=d; });
  const slots=[], today=new Date(); today.setHours(0,0,0,0);
  for(let i=6;i>=0;i--){ const dt=new Date(today); dt.setDate(dt.getDate()-i);
    const key=dt.getFullYear()+"-"+dt.getMonth()+"-"+dt.getDate();
    const d=byDay[key];
    slots.push({day_start:Math.floor(dt.getTime()/1000),
      rx:d?d.rx:0, tx:d?d.tx:0,
      total:d?d.total:0, has:!!d, today:i===0}); }
  return slots; }
function dayFull(ts){ return new Date(ts*1000).toLocaleDateString("en-GB",
  {weekday:"short", day:"numeric", month:"short"}); }
function dayTipHtml(d, idx, bottomPx, firstHas){
  const left=`clamp(78px, ${((idx+0.5)/7*100).toFixed(2)}%, calc(100% - 78px))`;
  const body=d.has
    ? `<span>↓ received <b data-tip="rx">${bytes(d.rx)}</b></span>
       <span>↑ sent <b data-tip="tx">${bytes(d.tx)}</b></span>
       <span class="tot">Total <b data-tip="total">${bytes(d.total)}</b></span>`
    : `<div class="note">No data — collecting since ${
        !firstHas||firstHas.today?"today":dayLabel(firstHas.day_start)}</div>`;
  return `<div class="dayTip" role="status" style="left:${left};bottom:${bottomPx}px">
    <b>${dayFull(d.day_start)}${d.today?" · today":""}</b>${body}</div>`; }
function dailyBarsHtml(daily){
  const slots=padDaily(daily);
  const max=Math.max(1,...slots.map(d=>d.total));
  const any=slots.some(d=>d.has);
  const selIdx=slots.findIndex(d=>d.day_start===OV_DAY_SEL);
  const tip=selIdx>=0 ? dayTipHtml(slots[selIdx], selIdx,
    Math.round(30 + (slots[selIdx].total
      ? Math.max(2,slots[selIdx].total/max*100)/100*104 : 0)),
    slots.find(d=>d.has)) : "";
  return `<div class="tk-daily">${tip}<div class="tk-bars">${slots.map(d=>
    `<button type="button" class="bar${d.today?" today":""}${d.has?"":" nodata"}${
      d.day_start===OV_DAY_SEL?" sel":""}" data-daybtn="${d.day_start}"
      aria-pressed="${d.day_start===OV_DAY_SEL}"
      aria-label="${dayFull(d.day_start)} ${d.has?bytes(d.total):"no data yet"}">
      <span class="track"><i data-day="${d.day_start}"
        style="height:${d.total?Math.max(2,d.total/max*100):0}%"></i></span>
      <span class="dl">${dayLabel(d.day_start)}</span></button>`).join("")}</div>${
    any?"":`<div class="tk-collect">collecting history…</div>`}</div>`;
}
function paintDaily(){
  const box=document.querySelector('[data-ov="daily"]'); if(!box||!DATA) return;
  box.innerHTML=dailyBarsHtml((DATA.overview&&DATA.overview.daily)||[]); }
function toast(msg, bad){ const t=$("#toast");
  /* A modal <dialog> lives in the top layer, above any z-index — a toast
     left in <body> is invisible while a dialog is open (errors looked
     silent). Park the toast inside the open dialog, else back in body. */
  const dlg=$("#dlg");
  const host=(dlg && dlg.open) ? dlg : document.body;
  if(t.parentNode!==host) host.appendChild(t);
  $("#toastTx").textContent=msg;
  $("#toastIc").innerHTML = bad
    ? '<svg viewBox="0 0 24 24"><path d="M12 9v5"/><circle cx="12" cy="17.5" r=".6"/><path d="M10.3 3.9L2.6 17.4A2 2 0 004.3 20.4h15.4a2 2 0 001.7-3L13.7 3.9a2 2 0 00-3.4 0z"/></svg>'
    : '<svg viewBox="0 0 24 24"><path d="M4 12.5l5.5 5.5L20 7"/></svg>';
  t.classList.toggle("err", !!bad);
  t.classList.remove("on","run"); void t.offsetWidth;
  t.classList.add("on","run"); clearTimeout(t._h);
  t._h=setTimeout(()=>t.classList.remove("on","run"), 3800); }
async function api(path, opts){
  opts = opts || {};
  const ctrl = new AbortController();
  const timer = setTimeout(()=>ctrl.abort(), opts.timeout || 15000);
  let r;
  try{
    r = await fetch(BASE + "api/" + path, Object.assign(
      {headers:{"Content-Type":"application/json","X-CSRF":CSRF},
       signal:ctrl.signal}, opts));
  }catch(e){
    throw new Error(e && e.name==="AbortError"
      ? "request timed out — check the connection and retry"
      : "network error — check the connection and retry");
  }finally{ clearTimeout(timer); }
  const j = await r.json().catch(()=>({}));
  if(r.status===401){ if(path!=="login" && !POLLING_PAUSED) showLogin();
    throw new Error(j.error || "unauthorized"); }
  if(!r.ok) throw new Error(j.error || ("HTTP "+r.status));
  return j;
}
const post = (path, body, timeout) => api(path,
  {method:"POST", body:JSON.stringify(body||{}), timeout});
async function downloadBackup(){
  const ctrl = new AbortController();
  const timer = setTimeout(()=>ctrl.abort(), 30000);
  try{
    const r = await fetch(BASE + "api/backup", {method:"POST",
      headers:{"Content-Type":"application/json","X-CSRF":CSRF},
      body:"{}", signal:ctrl.signal});
    if(r.status===401){ showLogin(); throw new Error("unauthorized"); }
    if(!r.ok){ const j=await r.json().catch(()=>({}));
      throw new Error(j.error || ("HTTP "+r.status)); }
    const blob = await r.blob();
    const cd = r.headers.get("Content-Disposition") || "";
    const m = cd.match(/filename="([^"]+)"/);
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = m ? m[1] : "wg-backup.tar.gz";
    document.body.appendChild(a); a.click();
    setTimeout(()=>{ URL.revokeObjectURL(a.href); a.remove(); }, 400);
    toast("Backup downloaded — it contains private keys, keep it secret");
  }catch(e){ toast(e.name==="AbortError" ? "backup timed out" : e.message, true); }
  finally{ clearTimeout(timer); }
}
async function act(fn){ if(BUSY){ toast("Another action is still running — wait a moment", true); return; }
  BUSY=true; updateBusy();
  let r;
  try{ r = await fn(); }
  catch(e){ toast(e.message, true); BUSY=false; updateBusy(); return; }
  if(r && r.message) toast(r.message);
  if(r && r.result) toast(r.result);
  try{ await refresh(); }
  catch(e){ toast("Action done, but refreshing the panel failed — pull to retry", true); }
  BUSY=false; updateBusy(); return r; }
function updateBusy(){
  document.querySelectorAll("[data-a='restart'], #pingAllT, #restartAll").forEach(b=>b.disabled=BUSY);
  document.querySelectorAll("[data-a='start'],[data-a='stop']").forEach(b=>{
    const t=DATA&&DATA.tunnels.find(x=>x.name===b.dataset.n);
    if(BUSY||!t){ b.disabled=BUSY; return; }
    b.disabled = b.dataset.a==="start"
      ? (t.up && stateOf(t)!=="no_reply") : !t.up;
  });
}

function applyAppearance(){
  const tc=document.getElementById("themeColor");
  if(tc) tc.content = document.body.dataset.t==="light" ? "#dbe1ef" : "#070707";
  const t=document.body.dataset.t||"dark";
  document.querySelectorAll(".themeSeg button").forEach(b=>{
    b.classList.toggle("on", b.dataset.theme===t);
    b.setAttribute("aria-pressed", b.dataset.theme===t?"true":"false"); });
  const a=document.body.dataset.accent||"signal";
  document.querySelectorAll(".accentDot").forEach(b=>{
    b.classList.toggle("on", b.dataset.accent===a);
    b.setAttribute("aria-pressed", b.dataset.accent===a?"true":"false"); });
}
function setAccent(a){
  if(["signal","azure","violet","ember","crimson","pink"].indexOf(a)<0) a="signal";
  document.body.dataset.accent=a;
  try{ localStorage.setItem("wgm_accent", a); }catch(e){}
  applyAppearance(); redrawCharts(); }
function setTheme(t){
  if(t!=="dark" && t!=="light") t="dark";
  document.body.dataset.t=t;
  try{ localStorage.setItem("wgm_theme", t); }catch(e){}
  applyAppearance(); redrawCharts(); }
function redrawCharts(){
  /* Appearance/resize: repaint canvases in place — never re-render,
     so form values, focus and scroll survive. */
  if(!DATA) return;
  if(SECTION==="tunnels") DATA.tunnels.forEach(t=>drawCardChart(t));
  const met=$("#metLive");
  if(met && typeof HIST!=="undefined"){
    const n=met.dataset.tunnel; if(n) spark("metLive", HIST[n]); }
}
let _resizeT=null;
window.addEventListener("resize", ()=>{
  clearTimeout(_resizeT);
  _resizeT=setTimeout(()=>{ dockIndicator(); redrawCharts(); }, 150); });
document.addEventListener("visibilitychange", ()=>{
  if(!document.hidden && AUTHED && CSRF && !POLLING_PAUSED)
    refresh().catch(()=>{}); });
document.addEventListener("click", e => {
  if(PORTAL && !PORTAL.el.contains(e.target) &&
     !PORTAL.anchor.contains(e.target)) closePortalMenu();
  const bar=e.target.closest ? e.target.closest("[data-daybtn]") : null;
  if(bar){ const ts=Number(bar.dataset.daybtn);
    OV_DAY_SEL = OV_DAY_SEL===ts ? null : ts; paintDaily(); return; }
  if(OV_DAY_SEL!=null && SECTION==="overview" &&
     !(e.target.closest && e.target.closest('[data-ov="daily"]'))){
    OV_DAY_SEL=null; paintDaily(); } });
document.addEventListener("keydown", e => {
  if(e.key==="Escape" && PORTAL) closePortalMenu(true); });

function stopAllPolling(){
  if(STATUS_TIMER){ clearInterval(STATUS_TIMER); STATUS_TIMER=null; }
  stopTermPoll();
  const d=document.getElementById("dlg");
  if(d && d.open) d.close();          // logs/details timers clear on close
  if(typeof closePortalMenu==="function") closePortalMenu();
}
function showLogin(){
  if(LOGIN_SHOWN && !AUTHED) return;  // render once; never disturb typing
  POLLING_PAUSED=false;
  AUTHED=false; LOGIN_SHOWN=true; CSRF="";
  stopAllPolling();
  TERM.open=false; TERM.phase="idle"; TERM.fakeFull=false;
  TERM.offset=0; TERM.sendBuf=""; termResetScreen();
  document.body.classList.remove("termFakeFull");
  document.body.classList.add("logged-out");
  /* clear sensitive DOM/state so no tunnel data remains on the page */
  DATA=null; HIST={}; PINGS={}; CHART_WIN={}; OV_DAY_SEL=null;
  RENDERED_SECTION=null; TUNNEL_SIG=null;
  SYS_HIST={cpu:[],ram:[],disk:[],swap:[],rx:[],tx:[]};
  $("#strip").innerHTML=""; $("#strip").hidden=true;
  $("#dock").innerHTML=""; $("#dockZ").hidden=true;
  $("#stickH").hidden=true; $("#logoutBtn").hidden=true;
  const db=$("#dlgBody"); if(db) db.innerHTML="";
  $("#app").innerHTML = `<div id="login">
    <div class="top">
      <div class="mk" aria-hidden="true"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M8 6V5a4 4 0 018 0v1"/><path d="M5 8h14a2 2 0 012 2v8a3 3 0 01-3 3H6a3 3 0 01-3-3v-8a2 2 0 012-2z"/><path d="M9 12h6"/></svg></div>
      <h1>Outbound</h1>
      <div class="sub">Sign in to the panel</div>
    </div>
    <form id="loginForm">
      <label class="lb" for="code">Access password</label>
      <div class="field">
        <input id="code" type="password" autocomplete="current-password"
          placeholder="Access password" autofocus required>
        <button type="button" class="toggle" id="codeToggle" aria-label="Show code" aria-pressed="false">
          <svg viewBox="0 0 24 24"><path d="M9.9 4.24A9.5 9.5 0 0 1 12 4c6.5 0 10 8 10 8a13.16 13.16 0 0 1-1.67 2.68"/><path d="M6.61 6.61A13.53 13.53 0 0 0 2 12s3 8 10 8a9.74 9.74 0 0 0 5.39-1.61"/><path d="M2 2l20 20"/><path d="M9.88 9.88a3 3 0 1 0 4.24 4.24"/></svg>
        </button>
      </div>
      <div class="err" id="loginErr" role="alert"><svg viewBox="0 0 24 24"><path d="M12 9v5"/><circle cx="12" cy="17.5" r=".6"/><path d="M10.3 3.9L2.6 17.4A2 2 0 004.3 20.4h15.4a2 2 0 001.7-3L13.7 3.9a2 2 0 00-3.4 0z"/></svg><span></span></div>
      <button type="submit" class="go" id="loginBtn"><span>Unlock</span>
        <svg viewBox="0 0 24 24"><path d="M9 18l6-6-6-6"/></svg></button>
    </form>
    <div class="foot">Telegram <b>none</b> · GitHub <b>HiccupRYU</b></div>
  </div>`;
  const EYE_ON='<svg viewBox="0 0 24 24"><path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7-10-7-10-7z"/><circle cx="12" cy="12" r="3"/></svg>';
  const EYE_OFF='<svg viewBox="0 0 24 24"><path d="M9.9 4.24A9.5 9.5 0 0 1 12 4c6.5 0 10 8 10 8a13.16 13.16 0 0 1-1.67 2.68"/><path d="M6.61 6.61A13.53 13.53 0 0 0 2 12s3 8 10 8a9.74 9.74 0 0 0 5.39-1.61"/><path d="M2 2l20 20"/><path d="M9.88 9.88a3 3 0 1 0 4.24 4.24"/></svg>';
  $("#codeToggle").onclick = () => { const i=$("#code"), t=$("#codeToggle");
    const show=i.type==="password"; i.type=show?"text":"password";
    t.innerHTML = show ? EYE_ON : EYE_OFF;
    t.setAttribute("aria-pressed", show);
    t.setAttribute("aria-label", show ? "Hide code" : "Show code");
    i.focus(); };
  $("#loginForm").onsubmit = async e => { e.preventDefault();
    const btn=$("#loginBtn"); if(btn.disabled) return; btn.disabled=true;
    try{ const r = await post("login", {code: $("#code").value});
      CSRF = r.csrf; start();
    }catch(err){ btn.disabled=false;
      const box=$("#loginErr");
      box.querySelector("span").textContent=err.message; box.classList.add("on");
      const i=$("#code"); i.focus(); i.select(); } };
  $("#code").focus();
}

/* Icon paths copied from BackPack v2.1.0 (js/lib/icons.js + dock markup),
   AGPL-3.0, Amin Mohammadi (AminMGMT). */
const ICONS = {
  overview:'<svg viewBox="0 0 24 24"><rect x="3" y="3" width="7" height="9" rx="2"/><rect x="14" y="3" width="7" height="5" rx="2"/><rect x="14" y="12" width="7" height="9" rx="2"/><rect x="3" y="16" width="7" height="5" rx="2"/></svg>',
  tunnels:'<svg viewBox="0 0 24 24"><path d="M4 12h4l3-7 3 14 3-7h3"/></svg>',
  terminal:'<svg viewBox="0 0 24 24"><rect x="3" y="4" width="18" height="16" rx="3"/><path d="M7 9l3 3-3 3"/><path d="M12.5 15H17"/></svg>',
  manage:'<svg viewBox="0 0 24 24"><path d="M4 7h10M18 7h2M4 17h4M12 17h8"/><circle cx="16" cy="7" r="2.2"/><circle cx="10" cy="17" r="2.2"/></svg>'};
const SECTIONS = [["overview","Overview"],["tunnels","Tunnels"],["terminal","Terminal"],
                  ["manage","Manage"]];
function dockIndicator(){
  const dock=$("#dock"), on=dock.querySelector("button.on"),
        ind=dock.querySelector(".dockInd");
  if(!on||!ind) return;
  const first=!ind.dataset.placed; ind.dataset.placed="1";
  if(first) ind.style.transition="none";
  ind.style.width = on.offsetWidth+"px";
  ind.style.transform = "translateX("+on.offsetLeft+"px)";
  if(first) requestAnimationFrame(()=>{ ind.style.transition=""; });
}
function renderDock(){
  if(!AUTHED) return;
  $("#dockZ").hidden = false;
  const dock=$("#dock"), n = DATA ? DATA.tunnels.length : 0;
  if(!dock.querySelector("button")){        // build once; indicator slides
    dock.innerHTML = '<span class="dockInd" aria-hidden="true"></span>' +
      SECTIONS.map(([id,label]) =>
      `<button data-sec="${id}" role="tab" aria-label="${label}">${ICONS[id]}<span>${label}</span>${id==="tunnels"?'<span class="n"></span>':""}</button>`).join("");
    dock.querySelectorAll("button").forEach(b =>
      b.onclick = () => { SECTION=b.dataset.sec;
        if(SECTION!=="terminal") stopTermPoll(); render(); });
    window.addEventListener("resize", dockIndicator);
  }
  dock.querySelectorAll("button").forEach(b=>{
    const on = b.dataset.sec===SECTION;
    if(b.classList.contains("on")!==on) b.classList.toggle("on", on);
    if(b.getAttribute("aria-selected")!==String(on))
      b.setAttribute("aria-selected", on);
    if(b.dataset.sec==="tunnels"){
      const badge=b.querySelector(".n");
      const txt=n?String(n):"";
      if(badge && badge.textContent!==txt) badge.textContent = txt; }
  });
  requestAnimationFrame(dockIndicator);
}
function stripTile(key,label,hist,max){
  return `<div class="t4"><div class="head6"><span class="v" data-strip="${key}"></span>
    <span class="k">${label}</span></div>
    ${cols(hist,max,key)}<div class="s" data-strip-sub="${key}"></div></div>`;
}
function renderStrip(){
  if(!AUTHED || !DATA) return; const s=DATA.system;
  const _hdr=`${s.hostname} · ${s.server_ip}`;
  if($("#hdrSub").textContent!==_hdr) $("#hdrSub").textContent=_hdr;
  const host=$("#strip"); host.hidden=false;
  if(!host.querySelector("[data-strip]")){   // build once, update in place after
    host.innerHTML = `<div class="sectitle"><h3>Server</h3><div class="ln"></div></div>
    <div class="RZ">
      ${stripTile("cpu","Processor",SYS_HIST.cpu,100)}
      ${stripTile("ram","Memory",SYS_HIST.ram,100)}
      ${stripTile("disk","Disk",SYS_HIST.disk,100)}
      ${stripTile("swap","Swap",SYS_HIST.swap,100)}
    </div>
    <div class="RZ rates">
      ${stripTile("rx","Download",SYS_HIST.rx,1)}
      ${stripTile("tx","Upload",SYS_HIST.tx,1)}
    </div>`;
  }
  const set=(k,v)=>{ const el=host.querySelector(`[data-strip="${k}"]`);
    if(el && el.innerHTML!==v) el.innerHTML=v; };
  const sub2=(k,v)=>{ const el=host.querySelector(`[data-strip-sub="${k}"]`);
    if(el && el.textContent!==v) el.textContent=v; };
  const la=s.load_avg||[s.load,0,0];
  set("cpu",s.cpu+"<em>%</em>");
  sub2("cpu",`${s.cores||1} cores · load ${la.map(v=>Number(v).toFixed(2)).join(", ")}`);
  set("ram",s.ram.percent+"<em>%</em>");
  sub2("ram",gib(s.ram.used)+" / "+gib(s.ram.total));
  set("disk",s.disk.percent+"<em>%</em>");
  sub2("disk",gib(s.disk.used)+" / "+gib(s.disk.total));
  if(s.ram.swap_total){ set("swap",(s.ram.swap_percent||0)+"<em>%</em>");
    sub2("swap",gib(s.ram.swap_used||0)+" / "+gib(s.ram.swap_total)); }
  else { set("swap","0<em>%</em>"); sub2("swap","not configured"); }
  const rxM=mbps(s.rx_rate), txM=mbps(s.tx_rate);
  set("rx",rxM+"<em>Mb/s</em>");
  sub2("rx","peak "+Math.max(0,...SYS_HIST.rx.slice(-22)).toFixed(2)+
       " Mb/s · last 22");
  set("tx",txM+"<em>Mb/s</em>");
  sub2("tx","peak "+Math.max(0,...SYS_HIST.tx.slice(-22)).toFixed(2)+
       " Mb/s · last 22");
  updateCols("cpu",SYS_HIST.cpu,100); updateCols("ram",SYS_HIST.ram,100);
  updateCols("disk",SYS_HIST.disk,100); updateCols("swap",SYS_HIST.swap,100);
  updateCols("rx",SYS_HIST.rx,Math.max(0.01,...SYS_HIST.rx.slice(-22)));
  updateCols("tx",SYS_HIST.tx,Math.max(0.01,...SYS_HIST.tx.slice(-22)));
}
/* Smooth flowing chart lines (BackPack style): Catmull-Rom spline
   converted to cubic Beziers, passing through every data point.
   Control points are clamped to the plot area so smoothing never
   dips below zero or overshoots the top. Visual only — data honest. */
function smoothPath(x, pts, base){
  const n=pts.length; if(!n) return;
  x.moveTo(pts[0][0], pts[0][1]);
  if(n===2){ x.lineTo(pts[1][0], pts[1][1]); return; }
  const cy=v=>Math.max(2, Math.min(base, v));
  for(let i=0;i<n-1;i++){
    const p0=pts[Math.max(0,i-1)], p1=pts[i], p2=pts[i+1],
          p3=pts[Math.min(n-1,i+2)], t=0.16;
    x.bezierCurveTo(
      p1[0]+(p2[0]-p0[0])*t, cy(p1[1]+(p2[1]-p0[1])*t),
      p2[0]-(p3[0]-p1[0])*t, cy(p2[1]-(p3[1]-p1[1])*t),
      p2[0], p2[1]);
  }
}
function rgbaOf(col, a){
  const m=/rgba?\(([^)]+)\)/.exec(col||"");
  if(m){ const p=m[1].split(",").map(Number);
    return `rgba(${p[0]},${p[1]},${p[2]},${a})`; }
  const hx=/^#([0-9a-f]{6})$/i.exec((col||"").trim());
  if(hx){ const v=parseInt(hx[1],16);
    return `rgba(${v>>16&255},${v>>8&255},${v&255},${a})`; }
  return col;
}
function spark(id, hist){
  const c=document.getElementById(id); if(!c) return;
  const sig=(hist||[]).length+":"+(hist&&hist.length?hist[hist.length-1].join(","):"")
    +":"+c.clientWidth+"x"+c.clientHeight+":"+document.body.dataset.t
    +":"+document.body.dataset.accent;
  if(c.dataset.sig===sig && c.dataset.prog==="1") return;
  c.dataset.sig=sig;
  if(!c.dataset.drawn){ c.dataset.drawn="1";
    if(!matchMedia("(prefers-reduced-motion: reduce)").matches){
      const t0=performance.now();
      const step=now=>{ c.dataset.prog=Math.min(1,(now-t0)/650);
        sparkDraw(c,hist);
        if(c.dataset.prog<1 && c.isConnected) requestAnimationFrame(step);
        else delete c.dataset.prog; };
      requestAnimationFrame(step); return; } }
  sparkDraw(c,hist);
}
function sparkDraw(c, hist){
  if(!hist||hist.length<2) hist=[[0,0],[0,0]];   // honest flat line
  const dpr=window.devicePixelRatio||1, w=c.clientWidth, h=c.clientHeight;
  if(!w||!h) return;
  if(c.width!==Math.round(w*dpr) || c.height!==Math.round(h*dpr)){
    c.width=w*dpr; c.height=h*dpr; }
  const x=c.getContext("2d"); x.setTransform(dpr,0,0,dpr,0,0);
  x.clearRect(0,0,w,h);
  const prog=parseFloat(c.dataset.prog||"1");
  if(prog<1){ x.save(); x.beginPath();
    x.rect(0,0,w*(1-Math.pow(1-prog,3)),h); x.clip(); }
  const cs=getComputedStyle(document.body);
  // Y-scale capped near the 95th percentile so one spike bucket does
  // not flatten the whole line (spikes clip at the top instead).
  const vals=hist.flatMap(p=>[p[0],p[1]]).sort((a,b)=>a-b);
  const rawMax=Math.max(1, vals[vals.length-1]||1);
  const p95=vals[Math.min(vals.length-1,
    Math.floor(vals.length*0.95))]||0;
  const max=p95>0 ? Math.max(1, Math.min(rawMax, p95*1.2)) : rawMax;
  const mark=document.querySelector(".HH .mk");
  const ac=mark?getComputedStyle(mark).backgroundColor:cs.getPropertyValue("--ac").trim();
  const base=h-3, top=5;
  const pts=k=>hist.map((p,i)=>[1+i/(hist.length-1)*(w-2),
                                base-Math.min(1,p[k]/max)*(base-top)]);
  if(c.classList.contains("metChart")){   // faint gridlines, details charts
    x.strokeStyle=rgbaOf(cs.getPropertyValue("--tx").trim()||"#fff",.07);
    x.lineWidth=1; x.beginPath();
    for(let g=1;g<=4;g++){ const gy=top+(base-top)*g/4;
      x.moveTo(0,Math.round(gy)+.5); x.lineTo(w,Math.round(gy)+.5); }
    x.stroke();
  }
  const down=pts(0);
  x.beginPath(); smoothPath(x, down, base);
  x.lineTo(w-1,h); x.lineTo(1,h); x.closePath();
  const grad=x.createLinearGradient(0,top,0,h);
  grad.addColorStop(0, rgbaOf(ac,.30));
  grad.addColorStop(1, rgbaOf(ac,0));
  x.fillStyle=grad; x.fill();
  [[ac,down,1.8],[cs.getPropertyValue("--faint").trim(),pts(1),1.5]]
  .forEach(([col,pp,lw])=>{
    x.beginPath(); x.strokeStyle=col; x.lineWidth=lw;
    x.lineJoin="round"; x.lineCap="round";
    smoothPath(x, pp, base); x.stroke(); });
  if(prog<1) x.restore();
}
function chartCaption(t){
  const cw=cwOf(t.name);
  if(cw.win==="live") return null;
  const d=cw.data;
  if(!d || d.collecting) return "collecting history…";
  const lbl=(CW_OPTS.find(o=>o[0]===cw.win)||[])[1]||"";
  return "↓ "+bytes(d.totals.rx)+" · ↑ "+bytes(d.totals.tx)+
         " in "+lbl.toLowerCase();
}
function collectingNote(d, win){
  // Shown while the chart domain is zoomed to the data collected so
  // far (history started inside the selected window). While history
  // is shorter than a window, every longer window shows the exact
  // same data — say so plainly instead of looking broken.
  if(!d || !d.first_sample || (d.coverage!=null && d.coverage>=1))
    return "";
  const dt=new Date(d.first_sample*1000), now=new Date();
  const hm=dt.toTimeString().slice(0,5);
  const sameDay=(a,b)=>a.getFullYear()===b.getFullYear() &&
    a.getMonth()===b.getMonth() && a.getDate()===b.getDate();
  const yest=new Date(now); yest.setDate(now.getDate()-1);
  const when=sameDay(dt,now) ? "today "+hm
    : sameDay(dt,yest) ? "yesterday "+hm
    : dt.toLocaleDateString(undefined,{day:"numeric",month:"short"})+" "+hm;
  const age=Math.max(0, Math.floor(((d.to||Date.now()/1000)-
    d.first_sample)));
  const dur=age<3600 ? Math.max(1,Math.round(age/60))+"m"
    : age<172800 ? Math.floor(age/3600)+"h "+
        Math.floor(age%3600/60)+"m"
    : Math.floor(age/86400)+"d "+Math.floor(age%86400/3600)+"h";
  const head="Collecting since "+when+" ("+dur+" so far) — ";
  // Zoom thresholds: a window stops zooming at 25% coverage
  // (24h at 6h of history, 7d at 42h, 30d at 7.5d).
  if(age<=86400)
    return head+"7d / 30d unlock as more history builds up";
  if(age<=7*86400)
    return head+"30d unlocks as more history builds up";
  const lbl=((CW_OPTS.find(o=>o[0]===win)||[])[1]||"this window")
    .toLowerCase();
  return head+lbl+" fills in over time";
}
function chartAxisHtml(d){
  // Start time left, "now" right; dates once the span passes ~2 days.
  if(!d || d.from==null || d.to==null) return "";
  const span=d.to-d.from;
  const f=ts=>{ const dt=new Date(ts*1000);
    return span<172800 ? dt.toTimeString().slice(0,5)
      : dt.toLocaleDateString(undefined,{day:"numeric",month:"short"})+
        " "+dt.toTimeString().slice(0,5); };
  return `<span>${f(d.from)}</span><span>now</span>`;
}
function drawCardChart(t){
  const cw=cwOf(t.name);
  const card=document.querySelector(`[data-tunnel="${CSS.escape(t.name)}"]`);
  const note=card && card.querySelector('[data-field="chartNote"]');
  if(note){
    const txt=cw.win==="live" ? "" : collectingNote(cw.data, cw.win);
    note.textContent=txt; note.hidden=!txt;
  }
  const axis=card && card.querySelector('[data-field="chartAxis"]');
  if(axis){
    const html=cw.win==="live" ? "" : chartAxisHtml(cw.data);
    if(axis.innerHTML!==html) axis.innerHTML=html;
    axis.hidden=!html;
  }
  if(cw.win==="live"){ spark("spark-"+t.name, HIST[t.name]); return; }
  const pts=(cw.data && cw.data.points)||[];
  spark("spark-"+t.name, pts.map(p=>[p.rx_rate,p.tx_rate]));
}
async function fetchChartHistory(name){
  const cw=cwOf(name);
  if(cw.win==="live") return;
  if(cw.loading){ cw.pending=true; return; }  // coalesce, never starve
  cw.loading=true;
  const seq=(cw.seq=(cw.seq||0)+1), win=cw.win;
  try{
    const data = await api("tunnel/history?name="+encodeURIComponent(name)+
                        "&window="+win);
    if(seq!==cw.seq || cw.win!==win) return;   // stale response: ignore
    cw.data = data;
    cw.fetched = Date.now();
  }catch(e){ /* keep last data; retry below / next refresh */ }
  cw.loading=false;
  if(cw.pending){ cw.pending=false;
    if(cw.win!=="live" && (cw.win!==win || Date.now()-cw.fetched>60000))
      fetchChartHistory(name); }
  const t=DATA && DATA.tunnels.find(x=>x.name===name);
  if(t && SECTION==="tunnels"){
    drawCardChart(t);
    const card=document.querySelector(`[data-tunnel="${CSS.escape(name)}"]`);
    const meta=card && card.querySelector('[data-field="meta"]');
    const cap=chartCaption(t);
    if(meta && cap) meta.textContent=cap;
  }
}
function cols(hist, max, key){
  const vals = hist.slice(-22);
  while(vals.length<22) vals.unshift(0);
  return `<div class="cols" data-cols="${key}">${vals.map((v,i)=>
    `<i class="${i===21?"now":""}" style="height:${Math.max(4,Math.min(100,v/max*100))}%"></i>`).join("")}</div>`;
}
function updateCols(key, hist, max){
  const box=document.querySelector(`[data-cols="${key}"]`); if(!box) return;
  const vals=hist.slice(-22); while(vals.length<22) vals.unshift(0);
  box.querySelectorAll("i").forEach((el,i)=>{
    el.style.height=Math.max(4,Math.min(100,vals[i]/max*100))+"%"; });
}
const IC = {
  edit:'<svg viewBox="0 0 24 24"><g transform="translate(0 -.8)"><path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 013 3L7 19l-4 1 1-4z"/></g></svg>',
  logs:'<svg viewBox="0 0 24 24"><g transform="translate(.4 0)"><path d="M8 3H6a2 2 0 00-2 2v14a2 2 0 002 2h9a2 2 0 002-2v-2"/><path d="M16 3h4v4"/><path d="M9 8h5M9 12h6M9 16h4"/></g></svg>',
  chart:'<svg viewBox="0 0 24 24"><g transform="translate(0 -1)"><path d="M3 20h18"/><path d="M6 16l4-5 3.5 3L20 6"/></g></svg>',
  dots:'<svg viewBox="0 0 24 24"><circle cx="5" cy="12" r="1.4"/><circle cx="12" cy="12" r="1.4"/><circle cx="19" cy="12" r="1.4"/></svg>',
  ping:'<svg viewBox="0 0 24 24"><path d="M22 12h-4l-3 9L9 3l-3 9H2"/></svg>',
  start:'<svg viewBox="0 0 24 24"><path transform="translate(-.7 0)" d="M7 4.5l12 7.5-12 7.5z"/></svg>',
  stop:'<svg viewBox="0 0 24 24"><rect x="6" y="6" width="12" height="12" rx="2"/></svg>',
  restart:'<svg viewBox="0 0 24 24" style="stroke-width:1.8"><path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/></svg>',
  replace:'<svg viewBox="0 0 24 24"><path d="M21 15v4a2 2 0 01-2 2H5a2 2 0 01-2-2v-4"/><path d="M17 8l-5-5-5 5"/><path d="M12 3v12"/></svg>',
  link:'<svg viewBox="0 0 24 24"><path d="M9 15l6-6"/><path d="M11 6l1-1a4.2 4.2 0 016 6l-1 1"/><path d="M13 18l-1 1a4.2 4.2 0 01-6-6l1-1"/></svg>',
  trash:'<svg viewBox="0 0 24 24"><path d="M4 7h16"/><path d="M9 7V5a1 1 0 011-1h4a1 1 0 011 1v2"/><path d="M6 7l1 13a1 1 0 001 1h8a1 1 0 001-1l1-13"/></svg>',
  copy:'<svg viewBox="0 0 24 24"><rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15H4a2 2 0 01-2-2V4a2 2 0 012-2h9a2 2 0 012 2v1"/></svg>',
  check:'<svg viewBox="0 0 24 24"><path d="M4 12.5l5.5 5.5L20 7"/></svg>'};
function pingOf(t){
  const p=PINGS[t.name], _now=nowS();
  const fresh=ts=>ts!=null && _now-ts<=90 && ts-_now<=90;   // stale ping = unknown
  // Freshest wins: a manual Ping all result vs the auto-ping in status.
  if(p && fresh(p.ts) && (t.ping_ts==null || (p.ts||0)>=t.ping_ts))
    return {ms:p.avg_ms, loss:p.loss_percent, ts:p.ts||null, known:true};
  if(fresh(t.ping_ts))
    return {ms:t.ping_ms, loss:t.ping_loss, ts:t.ping_ts, known:true};
  return {ms:null, loss:null, ts:null, known:false};
}
/* Computed health state, mirroring backend tunnel_state(): interface-up
   alone is NOT Online. Manual Ping results (PINGS) are fresher than the
   status payload, so recompute from pingOf() + handshake age. */
const STATE_LABEL={online:"Online",degraded:"Degraded",no_reply:"No reply",
  offline:"Offline",checking:"Checking\u2026"};
const STATE_CLS={online:"up",degraded:"degraded",no_reply:"noreply",
  offline:"down",checking:"checking"};
function stateOf(t){
  if(!t || !t.up) return "offline";
  const p=pingOf(t), hs=t.handshake_age==null?null:Math.max(0,t.handshake_age);
  if(p.known && (p.ms==null || (p.loss||0)>=100)) return "no_reply";
  if(hs==null || hs>180) return "no_reply";
  if(p.known && (p.loss||0)>=20) return "degraded";
  if(hs>=120) return "degraded";
  if(!p.known) return "checking";
  return "online";
}
function stateCounts(list){
  const c={online:0,degraded:0,no_reply:0,offline:0,checking:0};
  (list||[]).forEach(t=>c[stateOf(t)]++);
  return c;
}
function tunnelsChipText(list){
  const c=stateCounts(list), total=(list||[]).length;
  let txt=c.online+"/"+total+" online";
  if(c.degraded) txt+=" \u00b7 "+c.degraded+" degraded";
  if(c.no_reply) txt+=" \u00b7 "+c.no_reply+" no reply";
  if(c.offline) txt+=" \u00b7 "+c.offline+" offline";
  if(c.checking) txt+=" \u00b7 "+c.checking+" checking";
  return txt;
}
function watchdogPill(){
  const c=stateCounts(DATA?DATA.tunnels:[]);
  const bad=c.no_reply+c.offline;
  let txt=DATA.watchdog_active?"Watchdog is on":"Watchdog is off";
  if(c.no_reply) txt+=" \u00b7 "+c.no_reply+" no reply";
  if(c.degraded) txt+=" \u00b7 "+c.degraded+" degraded";
  if(c.offline) txt+=" \u00b7 "+c.offline+" offline";
  const cls=bad?"bad":((DATA.watchdog_active && !c.degraded)?"ok":"warn");
  return {cls, txt};
}
function headlineFor(t){
  const p=pingOf(t);
  if(t.up && p.ms!=null) return (Math.round(p.ms*10)/10)+"<em>ms</em>";
  return '<span class="dash">\u2014</span><em>ms</em>';
}
function metaFor(t){
  const cap=chartCaption(t);
  if(cap) return cap;
  const p=pingOf(t);
  let note="";
  if(t.up && !p.known) note=" · measuring ping…";
  else if(t.up && p.ms==null) note=" · ping no reply";
  return "↓ "+bytes(t.rx_rate)+"/s · ↑ "+bytes(t.tx_rate)+
    "/s · handshake "+age(t.handshake_age)+note+
    (t.enabled?"":" · disabled at boot");
}
function lossFor(t){
  const p=pingOf(t);
  return (t.up && p.loss!=null && p.loss>0)
    ? Math.round(p.loss)+"% loss" : "";
}
function tunnelCard(t){
  cwEnsure(t);
  const loss = lossFor(t), st = stateOf(t);
  return `<div class="card ${t.up?"":"off"} state-${st}" data-tunnel="${esc(t.name)}">
    <div class="mgrid"></div>
    <div class="inner">
      <div class="top"><span class="cc" data-field="cc">${esc((t.country||"??").toUpperCase())}</span>
        <div style="flex:1;min-width:0"><h3>${esc(t.name)}</h3>
        <div class="cap2"><span data-field="endpoint">${esc(t.flag)} ${esc(t.endpoint)}</span><span data-field="loss">${loss?" · "+loss:""}</span></div></div>
        <span class="st ${STATE_CLS[st]}" data-field="status"><i></i><span data-field="statusText">${STATE_LABEL[st]}</span></span></div>
      <div class="chips"><span class="chip">WireGuard</span>
        <span class="chip" data-field="chipV6">${t.ipv6?"IPv6":"IPv4 only"}</span>
        <span class="chip" data-field="chipTable">table ${t.mark ?? "-"}</span>
        <span class="cwWrap"><button class="cwBtn ${st==="online"?"online":STATE_CLS[st]}" data-cw="${esc(t.name)}"
          aria-haspopup="menu" aria-expanded="false" aria-label="Chart window for ${esc(t.name)}"><span class="dot"></span><span data-cw-label>${cwLabel(cwOf(t.name).win)}</span><svg viewBox="0 0 24 24"><path d="M6 9l6 6 6-6"/></svg></button>
        <span class="cwMenu" data-cw-menu="${esc(t.name)}" role="menu" hidden>
          <div class="cwTitle">Chart window</div>
          ${cwMenuHtml(t)}
        </span></span></div>
      <div class="headline" data-field="rate">${headlineFor(t)}</div>
      <div class="hcap" data-field="meta">${metaFor(t)}</div>
      <div class="route" data-field="route"><b>SERVER</b> ${esc(DATA.system.server_ip)} <span>→</span>
        <b>${esc((t.country||"").toUpperCase())}</b> ${esc(t.endpoint)}</div>
      <canvas class="spark" id="spark-${esc(t.name)}" role="img" aria-label="Traffic chart for ${esc(t.name)}"></canvas>
      <div class="chartAxis" data-field="chartAxis" hidden></div>
      <div class="chartNote" data-field="chartNote" hidden></div>
    </div>
    <div class="mfoot">
      <span class="tot" data-field="totals">↓ ${bytes(t.rx)}&nbsp;&nbsp;↑ ${bytes(t.tx)}</span>
      <button class="icBtn" data-a="rename" data-n="${esc(t.name)}" title="Edit" aria-label="Edit ${esc(t.name)}">${IC.edit}</button>
      <button class="icBtn" data-a="logs" data-n="${esc(t.name)}" title="Logs" aria-label="Logs ${esc(t.name)}">${IC.logs}</button>
      <button class="icBtn" data-a="metrics" data-n="${esc(t.name)}" title="Tunnel details" aria-label="Tunnel details ${esc(t.name)}">${IC.chart}</button>
      <span class="menuWrap"><button class="icBtn" data-menu="${esc(t.name)}" title="More" aria-haspopup="menu" aria-expanded="false" aria-label="More actions for ${esc(t.name)}">${IC.dots}</button>
      <span class="menu" data-menu-for="${esc(t.name)}" hidden>
        <button data-a="start" data-n="${esc(t.name)}" ${BUSY||(t.up&&st!=="no_reply")?"disabled":""}>${IC.start}<span>Start</span></button>
        <button data-a="stop" data-n="${esc(t.name)}" ${BUSY||!t.up?"disabled":""}>${IC.stop}<span>Stop</span></button>
        <button data-a="restart" data-n="${esc(t.name)}" ${BUSY?"disabled":""}>${IC.restart}<span>Restart</span></button>
        <div class="mdiv"></div>
        <button data-a="replace" data-n="${esc(t.name)}">${IC.replace}<span>Replace…</span></button>
        <button data-a="outbound" data-n="${esc(t.name)}">${IC.link}<span>Outbound…</span></button>
        <button data-a="ping" data-n="${esc(t.name)}">${IC.ping}<span>Ping…</span></button>
        <div class="mdiv"></div>
        <button class="danger" data-a="remove" data-n="${esc(t.name)}">${IC.trash}<span>Delete</span></button>
      </span></span>
    </div></div>`;
}
async function outboundsDialog(){
  let r;
  try{ r=await api("outbounds"); }
  catch(e){ toast(e.message,true); return; }
  dialog("Xray outbounds", codeBlock(JSON.stringify(r.outbounds,null,2)) + `
    <p class="muted" style="margin-top:10px">Add a routing rule per tag, e.g.
    {"type":"field","inboundTag":["YOUR-INBOUND"],"outboundTag":"${esc(DATA.tunnels[0]?.name||"name")}"}</p>`);
}
/* Health check modal: summary pills + per-tunnel glass cards.
   Backend returns structured {name, checks:[{state,text}]}; the technical
   parenthetical in each text becomes a muted mono detail line. */
function hcParse(c){
  let label=String(c.text||""), detail="", hint="";
  const m=label.match(/^(.*?)\s*\((.*)\)\s*$/s);
  if(m){ label=m[1].trim(); detail=m[2].trim(); }
  const t=label.toLowerCase();
  if(c.state==="bad" || c.state==="warn"){
    if(t.includes("ipv6") && (t.includes("main table") || t.includes("leak")))
      hint="Run migrate in Outbound for this IPv4-only tunnel, so IPv6 is dropped instead of leaving through the main table.";
    else if(t.includes("no fwmark"))
      hint="This config has no fwmark/table. Replace the tunnel config or run migrate in Outbound.";
    else if(t.includes("fwmark rule is missing"))
      hint="Restart the tunnel; if it stays missing, run migrate in Outbound.";
    else if(t.includes("duplicate fwmark"))
      hint="Harmless, but restarting the tunnel cleans the duplicate rules up.";
    else if(t.includes("blackhole route missing"))
      hint="Run migrate in Outbound so marked traffic is dropped while the tunnel is down.";
    else if(t.includes("would leak") || t.includes("does not use"))
      hint="Marked traffic is not fail-closed right now. Stop the tunnel and check its routing before using it.";
    else if(t.includes("interface is down"))
      hint="Start the tunnel from its card or the ⋯ menu.";
    else if(t.includes("not answering") || t.includes("handshake never") || t.includes("handshake"))
      hint="The peer is not answering. Check the endpoint server is running, its UDP port is open, and the config keys still match.";
  }
  label=label.replace(/\s*-\s*run migrate.*$/i,"").trim();
  return {state:c.state, label, detail, hint};
}
function hcStatus(checks){
  if(checks.some(c=>c.state==="bad")) return "bad";
  if(checks.some(c=>c.state==="warn")) return "warn";
  return "ok";
}
function hcCard(x){
  const t=(DATA && DATA.tunnels.find(y=>y.name===x.name)) || {};
  const st=hcStatus(x.checks);
  const pill={ok:"Healthy",warn:"Warning",bad:"Problem"}[st];
  const rows=x.checks.map(raw=>{
    const c=hcParse(raw);
    const ic={ok:"✓",bad:"✗",warn:"!",info:"i"}[c.state]||"i";
    return `<div class="hcRow ${c.state}"><span class="hcIc">${ic}</span>
      <span class="hcTx"><span class="hl">${esc(c.label)}</span>
      ${c.detail?`<span class="hd">${esc(c.detail)}</span>`:""}
      ${c.hint?`<span class="hh"><b>What to do:</b> ${esc(c.hint)}</span>`:""}
      </span></div>`; }).join("");
  return `<div class="hcCard ${st==="ok"?"":st}">
    <div class="hcHead"><span class="cc">${esc((t.country||"??").toUpperCase())}</span>
      <span class="hn"><b>${esc(x.name)}</b>
      <small>${esc(t.flag||"")} ${esc((t.country||"").toUpperCase())}${t.endpoint?" · "+esc(t.endpoint):""} · WireGuard</small></span>
      <span class="hcPill ${st}"><i></i>${pill}</span></div>${rows}</div>`;
}
function hcReport(results){
  const lines=["Outbound health check — "+new Date().toLocaleString(),""];
  results.forEach(x=>{
    lines.push(x.name+" ["+{ok:"Healthy",warn:"Warning",bad:"Problem"}[hcStatus(x.checks)]+"]");
    x.checks.forEach(c=>lines.push("  "+
      {ok:"✓",bad:"✗",warn:"!",info:"i"}[c.state]+" "+c.text));
    lines.push(""); });
  return lines.join("\n").trim();
}
function checkAllDialog(){
  act(async()=>{
    const r = await post("check-all");
    const rank={bad:0,warn:1,ok:2};
    const results=[...(r.results||[])].sort((a,b)=>
      rank[hcStatus(a.checks)]-rank[hcStatus(b.checks)]);
    if(!results.length){
      dialog("Health check", `<div class="hcEmpty">No tunnels yet.<br>
        Add a tunnel first, then run the health check again.</div>`, true);
      return {}; }
    const okN=results.filter(x=>hcStatus(x.checks)==="ok").length;
    const badN=results.filter(x=>hcStatus(x.checks)==="bad").length;
    const warnN=results.length-okN-badN;
    const summary = (!badN && !warnN)
      ? `<div class="hcBanner"><span class="bic">✓</span><span>
          <b>All ${results.length} tunnel${results.length===1?"":"s"} healthy</b>
          <span>Routing, fail-closed blackhole and IPv6 checks pass everywhere.</span></span></div>`
      : `<div class="hcSum">
          ${badN?`<span class="hcSumPill bad"><i></i>${badN} with problems</span>`:""}
          ${warnN?`<span class="hcSumPill warn"><i></i>${warnN} with warnings</span>`:""}
          ${okN?`<span class="hcSumPill ok"><i></i>${okN} healthy</span>`:""}
        </div>`;
    dialog("Health check", summary + results.map(hcCard).join("") + `
      <div class="dlgFoot"><span class="cnt">${results.length} tunnel${results.length===1?"":"s"} checked</span>
      <button id="hcCopy" type="button">Copy report</button>
      <button type="button" onclick="document.getElementById('dlg').close()">Close</button></div>`, true);
    const cb=$("#hcCopy");
    if(cb) cb.onclick=()=>copyText(hcReport(results), cb);
    return {}; });
}
function render(){
  closePortalMenu();
  if(SECTION!=="terminal" && TERM.fakeFull){
    TERM.fakeFull=false;
    document.body.classList.remove("termFakeFull"); }
  if(!AUTHED || !CSRF) return;
  renderDock(); renderStrip();
  if(!DATA){ $("#app").innerHTML="<p class='muted' style='padding:22px 0'>Loading…</p>"; return; }
  const s=DATA.system, t=DATA.tunnels, app=$("#app");
  if(SECTION==="overview"){
    const rxTot=t.reduce((a,x)=>a+x.rx,0), txTot=t.reduce((a,x)=>a+x.tx,0);
    const tot=Math.max(1,rxTot+txTot);
    const act=(id,icon,title,desc)=>`<button class="actCard" id="${id}">
      <span class="aic">${icon}</span><span class="atx"><b>${title}</b><span class="adesc">${desc}</span></span></button>`;
    const I={
      health:'<svg viewBox="0 0 24 24"><path d="M22 12h-4l-3 9L9 3l-3 9H2"/></svg>',
      gear:ICONS.manage,
      backup:'<svg viewBox="0 0 24 24"><path d="M21 15v4a2 2 0 01-2 2H5a2 2 0 01-2-2v-4"/><path d="M7 10l5 5 5-5"/><path d="M12 15V3"/></svg>',
      out:'<svg viewBox="0 0 24 24"><rect x="3" y="4" width="18" height="7" rx="2"/><rect x="3" y="14" width="18" height="7" rx="2"/><path d="M7 7.5h.01"/><path d="M7 17.5h.01"/></svg>'};
    const daily=(DATA.overview&&DATA.overview.daily)||[];
    const kv2=(label,value,ov)=>`<div class="kv2"><span>${label}</span><b${ov?` data-ov="${ov}"`:""}>${value}</b></div>`;
    app.innerHTML = `
    <div class="sectitle"><h3>Overview</h3><div class="ln"></div></div>
    <span class="warnpill ${watchdogPill().cls}" data-pill="watchdog"><i></i><span data-pill-text>${watchdogPill().txt}</span></span>
    <div class="sectitle"><h3>This server</h3><div class="ln"></div></div>
    <div class="tk">
      <span class="tk-num" data-ov="tkTotal">${bytes(rxTot+txTot)}</span>
      <span class="tk-cap">carried since this server was set up</span>
      <div class="tk-chips">
        <span class="tk-chip"><i class="sent"></i><span data-ov="tkTx">${bytes(txTot)} sent</span></span>
        <span class="tk-chip"><i class="recv"></i><span data-ov="tkRx">${bytes(rxTot)} received</span></span>
        <span class="tk-chip"><span data-ov="tkUp">${tunnelsChipText(t)}</span></span>
      </div>
      <div class="tk-split"><i class="sent" data-ov="splitTx" style="--w:${(txTot/tot*100).toFixed(1)}%"></i><i class="recv" data-ov="splitRx" style="--w:${(rxTot/tot*100).toFixed(1)}%"></i></div>
      <div data-ov="daily">${dailyBarsHtml(daily)}</div>
    </div>
    <div class="actGrid">
      ${act("ovHealth",I.health,"Health check","Check all tunnels")}
      ${act("ovManage",I.gear,"Manage","Watchdog &amp; panel")}
      ${act("ovBackup",I.backup,"Backup","Download configs")}
      ${act("ovOutbounds",I.out,"Xray outbounds","Routing tags")}
    </div>
    <div class="mcard srvCard"><div class="infoGrid">
        ${kv2("Host",esc(s.hostname))}
        ${kv2("Version",esc(s.wgm_version||"Outbound 2.0.0"))}
        ${kv2("OS",esc(s.os_short||s.os||"Linux"))}
        ${kv2("Location",esc(locationText(s)),"location")}
        ${kv2("ISP",esc(s.isp||"—"),"isp")}
        ${kv2("IPv4",esc(s.server_ip))}
        ${kv2("Uptime",fmtUptime(s.uptime),"uptime")}
        ${kv2("Congestion",esc(String(s.congestion||"—").toUpperCase()))}
        ${kv2("WireGuard",esc(s.wg_version))}
        ${kv2("IPv6",s.ipv6?"on":"off")}
    </div></div>
`;
    $("#ovHealth").onclick = checkAllDialog;
    $("#ovManage").onclick = ()=>{ SECTION="manage"; render(); };
    $("#ovBackup").onclick = downloadBackup;
    $("#ovOutbounds").onclick = outboundsDialog;
  } else if(SECTION==="tunnels"){
    app.innerHTML = `<div class="sech2"><h2>Tunnels</h2><span class="cnt">${t.length}</span>
      <span class="sp"></span>
      <button class="sb" id="pingAllT" ${BUSY?"disabled":""}>Ping all</button>
      <button class="sb" id="restartAll" ${BUSY?"disabled":""}>Restart all</button>
      <button class="sb primary" id="addBtn">Add tunnel</button></div>
      <div class="grid">${t.map(tunnelCard).join("") ||
        `<div class="empty"><b>No tunnels</b><span>Add one from a WireGuard .conf — paste it and the panel writes the fail-closed config exactly like Outbound.</span>
         <button class="sb primary" id="addBtn2">Add tunnel</button></div>`}</div>`;
    const ab=$("#addBtn"); if(ab) ab.onclick = addDialog;
    const pa=$("#pingAllT"); if(pa) pa.onclick = () => act(async()=>{
      const r = await post("tunnel/ping-all");
      r.results.forEach(p=>{ p.ts=nowS(); PINGS[p.name]=p; });
      return {message:"Ping test complete"}; });
    const ra=$("#restartAll"); if(ra) ra.onclick = () => act(async()=>{
      const r = await post("tunnel/restart-all");
      const bad=r.results.filter(x=>!x.ok);
      if(bad.length) dialog("Restart all", r.results.map(x=>
        `<div class="${x.ok?"chk-ok":"chk-bad"}">${x.ok?"✓":"✗"} ${esc(x.name)} — ${esc(x.message)}</div>`).join(""));
      return {message:r.message}; });
    const ab2=$("#addBtn2"); if(ab2) ab2.onclick = addDialog;
    t.forEach(x=>{ drawCardChart(x);
      const cw=cwOf(x.name);
      if(cw.win!=="live" && Date.now()-cw.fetched>60000) fetchChartHistory(x.name); });
    bindTunnelButtons();
  } else if(SECTION==="terminal"){
    const host=esc(s.hostname);
    const TSVG={
      power:'<svg viewBox="0 0 24 24"><path d="M12 3v8"/><path d="M6.3 7.5a8 8 0 1011.4 0"/></svg>',
      again:'<svg viewBox="0 0 24 24" style="stroke-width:1.8"><path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/></svg>',
      clear:'<svg viewBox="0 0 24 24"><path d="M4 7h16"/><path d="M9 7V4h6v3"/><path d="M6 7l1 13h10l1-13"/></svg>',
      full:TERM_FULL_SVG,
      shield:'<svg viewBox="0 0 24 24"><path d="M12 3l8 3v6c0 4.5-3.4 8.3-8 9-4.6-.7-8-4.5-8-9V6z"/><path d="M9 12l2 2 4-4"/></svg>'};
    const KEYS=TERM_KEYS;
    app.innerHTML = `<div class="termWrap" id="termWrap">
      <div class="sech2 termHead"><h2>Terminal</h2>
      <span class="termPill" id="termPill">Not open</span><span class="sp"></span>
      <div class="termTools">
      <button type="button" class="termBtn" id="termFontDown" title="Smaller text" aria-label="Smaller terminal text">A−</button>
      <button type="button" class="termBtn" id="termFontUp" title="Larger text" aria-label="Larger terminal text">A+</button>
      <button type="button" class="termBtn" id="termClear" title="Clear the screen" aria-label="Clear terminal">${TSVG.clear}</button>
      <button type="button" class="termBtn" id="termFull" title="Full screen" aria-label="Full screen">${TSVG.full}</button>
      <button type="button" class="termBtn newShell" id="termNew" title="Open a new shell">${TSVG.again}<span>New shell</span></button>
      </div></div>
      <div class="termWin" id="termWin">
        <div class="termBar"><span class="lights"><i></i><i></i><i></i></span>
          <span class="tt"><b>root@${host}</b><small>login shell</small></span>
          <span class="led" title="Connection"></span></div>
        <div class="termBody" id="termBody">
          <div id="termOut" style="font-size:${TERM.font}px" aria-label="Terminal output"></div>
          <textarea id="termInput" aria-label="Terminal input" autocomplete="off"
            autocapitalize="none" autocorrect="off" spellcheck="false"
            enterkeyhint="enter"> </textarea>
          <div class="termClosed" id="termClosed">
            <div class="tic"><span>&gt;_</span></div>
            <h3>A root shell on ${host}</h3>
            <p>Everything you could do over SSH, from here. Opening one is written
            to the audit record, so it is never a secret that a shell was opened.</p>
            <button type="button" class="openShell" id="termOpen">${TSVG.power}Open a shell</button>
            <small class="tfoot">${TSVG.shield}Browser sessions only — login code required.</small>
          </div>
        </div>
        <div class="termKeys" id="termKeys">${KEYS.map(([l],i)=>
          `<button type="button" data-ki="${i}">${esc(l)}</button>`).join("")}</div>
      </div></div>`;
    bindTerminal();
  } else if(SECTION==="manage"){
    const st = DATA.panel_access;
    app.innerHTML = `<div class="sech2"><h2>Manage</h2></div><div class="grid3">
      <div class="mcard"><h3>Watchdog</h3>
        <p class="muted">Checks every 30s, restarts stale tunnels (handshake &gt; 180s).
        Status: <b data-field="wdStatus" class="${DATA.watchdog_active?"up":"warn"}">${DATA.watchdog_active?"ON":"OFF"}</b></p>
        <div class="row"><button id="wdBtn">Status &amp; log</button>
        <button id="wdToggle">${DATA.watchdog_active?"Disable timer":"Enable timer"}</button></div></div>
      <div class="mcard"><h3>Xray outbounds</h3>
        <p class="muted">Freedom outbounds with each tunnel's fwmark, ready to paste
        into your Xray / Marzban / PasarGuard config.</p>
        <div class="row"><button id="obBtn">Show all outbounds JSON</button></div></div>
      <div class="mcard"><h3>Backup</h3>
        <p class="muted">Download every tunnel .conf as a .tar.gz. It contains private
        keys — keep it secret.</p>
        <div class="row"><button id="bakBtn">Download backup</button></div></div>
      <div class="mcard"><h3>Health check</h3>
        <p class="muted">Policy routing, fail-closed blackhole and IPv6 leak checks
        for every tunnel (Outbound's check-all).</p>
        <div class="row"><button id="chkAllBtn">Check all tunnels</button></div></div>
      <div class="mcard"><h3>Panel access</h3>
        <div class="kv"><span>Port (configured)</span><b>${st.configured_port ?? st.port}</b></div>
        <div class="kv"><span>Port (listening now)</span><b>${st.listening_port ?? "—"}</b></div>
        <div class="kv"><span>Secret path</span><b>/${esc(st.secret_path)}/</b></div>
        <p class="muted" style="margin-top:10px">Anyone with the full URL still needs the login code.
        Changing the secret path applies immediately and signs everyone out;
        changing the port takes effect after restarting the panel
        (<b>systemctl restart wgm-panel</b>).${st.restart_required?" <b>Restart required: configured settings differ from the running listener.</b>":""}</p>
        <label for="setPort">New port</label><input id="setPort" type="number" min="1" max="65535" value="${st.port}">
        <label for="setPath">New secret path (letters/numbers, 8-64)</label>
        <input id="setPath" value="${esc(st.secret_path)}">
        <div class="row"><button class="primary" id="setSave">Save port &amp; path</button></div></div>
      <div class="mcard"><h3>Login code</h3>
        <p class="muted">Generate a fresh 8-digit code.
        ${st.tls_enabled ? "HTTPS certificate is ON." : ""}
        All sessions sign out when the code changes.</p>
        <div class="row"><button id="codeBtn">Generate new login code</button></div>
        <p id="newCode" class="big" style="margin-top:12px"></p></div>
      <div class="mcard"><h3>Appearance</h3>
        <p class="muted">Dark or light theme and accent color. Saved in this browser.</p>
        <div class="themeSeg" role="group" aria-label="Theme">
          <button type="button" data-theme="dark">Dark</button><button type="button" data-theme="light">Light</button>
        </div>
        <p class="accentLbl">Accent color</p>
        <div class="accentRow" role="group" aria-label="Accent color"><button type="button" class="accentDot" data-accent="signal" style="--dot:#34c759" title="Signal green" aria-label="Signal green accent"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4.5 12.5l5 5L19.5 7"/></svg></button><button type="button" class="accentDot" data-accent="azure" style="--dot:#2fb9e8" title="Azure blue" aria-label="Azure blue accent"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4.5 12.5l5 5L19.5 7"/></svg></button><button type="button" class="accentDot" data-accent="violet" style="--dot:#8b5cf6" title="Violet purple" aria-label="Violet purple accent"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4.5 12.5l5 5L19.5 7"/></svg></button><button type="button" class="accentDot" data-accent="ember" style="--dot:#f6511d" title="Ember orange" aria-label="Ember orange accent"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4.5 12.5l5 5L19.5 7"/></svg></button><button type="button" class="accentDot" data-accent="crimson" style="--dot:#e0233c" title="Crimson red" aria-label="Crimson red accent"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4.5 12.5l5 5L19.5 7"/></svg></button><button type="button" class="accentDot" data-accent="pink" style="--dot:#ec4899" title="Pink" aria-label="Pink accent"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4.5 12.5l5 5L19.5 7"/></svg></button></div></div>
      <div class="mcard"><h3>System</h3>
        <div class="kv"><span>Kernel</span><b>${esc(s.kernel)}</b></div>
        <div class="kv"><span>Congestion / qdisc</span><b>${esc(s.congestion)} / ${esc(s.qdisc)}</b></div>
        <div class="kv"><span>IP forward</span><b>${esc(s.ip_forward)}</b></div>
        <div class="kv"><span>WireGuard</span><b>${esc(s.wg_version)}</b></div>
        <div class="kv"><span>Uptime</span><b data-ov="uptime">${fmtUptime(s.uptime)}</b></div>
        <div class="kv"><span>Panel</span><b>v${esc(s.panel_version)}</b></div></div>
    </div>`;
    $("#wdBtn").onclick = watchdogDialog;
    $("#wdToggle").onclick = () => act(()=>post("watchdog/toggle",
      {enable: !DATA.watchdog_active}));
    $("#obBtn").onclick = outboundsDialog;
    $("#bakBtn").onclick = downloadBackup;
    $("#chkAllBtn").onclick = checkAllDialog;
    $("#setSave").onclick = async()=>{
      const btn=$("#setSave"); if(btn.disabled) return; btn.disabled=true;
      try{
        const r=await post("panel-access",
          {port: parseInt($("#setPort").value,10),
           secret_path: $("#setPath").value.trim()});
        toast(r.message);
        if(r.path_changed && !r.port_changed && r.new_url){
          setTimeout(()=>{ location.href="/"+(r.secret_path||"")+"/"; }, 1200);
        } else if(r.path_changed && r.new_url){
          dialog("Panel access changed",
            `<p class="muted">${esc(r.message)}</p>
             <p class="muted" style="margin-top:10px">After restarting, use:</p>
             ${codeBlock(r.configured_url||r.new_url)}`);
        } else { btn.disabled=false; refresh().catch(()=>{}); }
      }catch(e){ btn.disabled=false; toast(e.message,true); } };
    $("#codeBtn").onclick = async()=>{
      const btn=$("#codeBtn"); if(btn.disabled) return; btn.disabled=true;
      // The reset bumps the auth epoch, so the next status poll would
      // 401 and wipe this screen (with the new code) via showLogin().
      // Pause polling before the request and keep it paused while the
      // code is displayed; showLogin() unpauses for the next session.
      POLLING_PAUSED=true;
      try{ const r = await post("panel-access/reset-code");
        stopAllPolling(); AUTHED=false;
        $("#newCode").textContent = r.code;
        toast("New login code generated — sign in again");
        setTimeout(()=>showLogin(), 2500);
      }catch(e){ POLLING_PAUSED=false; btn.disabled=false;
        toast(e.message, true); } };
    document.querySelectorAll(".themeSeg button").forEach(b =>
      b.onclick = () => setTheme(b.dataset.theme));
    document.querySelectorAll(".accentDot").forEach(b =>
      b.onclick = () => setAccent(b.dataset.accent));
    applyAppearance();
  }
  RENDERED_SECTION = SECTION;
  TUNNEL_SIG = t.map(x=>x.name).join("|");
}
/* Poll updates: mutate dynamic values in the existing DOM only.
   Never touches #app structure, dialogs, inputs, or scroll position. */
function setText(el, v){ if(el && el.textContent!==v) el.textContent=v; }
function updateInPlace(){
  renderDock(); renderStrip();
  const s=DATA.system, t=DATA.tunnels;
  const ov=k=>document.querySelector(`[data-ov="${k}"]`);
  if(SECTION==="overview"){
    const rxTot=t.reduce((a,x)=>a+x.rx,0), txTot=t.reduce((a,x)=>a+x.tx,0);
    const tot=Math.max(1,rxTot+txTot);
    const wp=document.querySelector('[data-pill="watchdog"]');
    if(wp){ const w=watchdogPill(); wp.className="warnpill "+w.cls;
      setText(wp.querySelector("[data-pill-text]"), w.txt); }
    setText(ov("tkTotal"),bytes(rxTot+txTot));
    setText(ov("tkTx"),bytes(txTot)+" sent");
    setText(ov("tkRx"),bytes(rxTot)+" received");
    setText(ov("tkUp"),tunnelsChipText(t));
    if(ov("splitTx")) ov("splitTx").style.setProperty("--w",(txTot/tot*100).toFixed(1)+"%");
    if(ov("splitRx")) ov("splitRx").style.setProperty("--w",(rxTot/tot*100).toFixed(1)+"%");
    setText(ov("location"),locationText(s));
    setText(ov("isp"),s.isp||"—");
    const daily=(DATA.overview&&DATA.overview.daily)||[];
    const dailyBox=ov("daily");
    if(dailyBox){
      const slots=padDaily(daily);
      const bars=dailyBox.querySelectorAll("[data-day]");
      const sameDays=bars.length===slots.length && slots.every((d,i)=>
        Number(bars[i].dataset.day)===d.day_start);
      if(sameDays){
        const barMax=Math.max(1,...slots.map(d=>d.total));
        slots.forEach((d,i)=>{ bars[i].style.height=
            (d.total?Math.max(2,d.total/barMax*100):0)+"%";
          const btn=bars[i].closest("[data-daybtn]");
          if(btn){
            btn.classList.toggle("today", !!d.today);
            btn.classList.toggle("nodata", !d.has);
            btn.classList.toggle("sel", d.day_start===OV_DAY_SEL);
            btn.setAttribute("aria-pressed", d.day_start===OV_DAY_SEL);
            btn.setAttribute("aria-label", dayFull(d.day_start)+" "+
              (d.has?bytes(d.total):"no data yet")); } });
        if(OV_DAY_SEL!=null){
          const si=slots.findIndex(d=>d.day_start===OV_DAY_SEL);
          const tipEl=dailyBox.querySelector(".dayTip");
          if(si<0){ OV_DAY_SEL=null; paintDaily(); }
          else if(tipEl){ const d=slots[si];
            const set=(k,v)=>{ const el=tipEl.querySelector(`[data-tip="${k}"]`);
              if(el) el.textContent=v; };
            set("rx",bytes(d.rx)); set("tx",bytes(d.tx));
            set("total",bytes(d.total));
            tipEl.style.bottom=Math.round(30+(d.total
              ? Math.max(2,d.total/barMax*100)/100*104 : 0))+"px"; }
          else paintDaily(); }
        // first samples arrived: drop the collecting note once
        if(slots.some(d=>d.has)){ const c=dailyBox.querySelector(".tk-collect");
          if(c) c.remove(); }
      } else {
        dailyBox.innerHTML=dailyBarsHtml(daily);   // day rolled over
      }
    }
  }
  if(SECTION==="tunnels"){
    t.forEach(x=>{
      const card=document.querySelector(`[data-tunnel="${CSS.escape(x.name)}"]`);
      if(!card) return;
      card.classList.toggle("off",!x.up);
      const xst=stateOf(x);
      card.className=card.className.replace(/state-\S+/,"state-"+xst);
      const st=card.querySelector('[data-field="status"]');
      if(st){ st.className="st "+STATE_CLS[xst];
        setText(st.querySelector('[data-field="statusText"]'),STATE_LABEL[xst]); }
      if(SECTION==="tunnels"){
        setText(card.querySelector('[data-field="cc"]'),
                (x.country||"??").toUpperCase());
        setText(card.querySelector('[data-field="endpoint"]'),
                (x.flag||"")+" "+(x.endpoint||""));
        setText(card.querySelector('[data-field="chipV6"]'),
                x.ipv6?"IPv6":"IPv4 only");
        setText(card.querySelector('[data-field="chipTable"]'),
                "table "+(x.mark ?? "-"));
        const routeEl=card.querySelector('[data-field="route"]');
        if(routeEl){
          const routeHtml=`<b>SERVER</b> ${esc(DATA.system.server_ip)} <span>→</span> <b>${esc((x.country||"").toUpperCase())}</b> ${esc(x.endpoint)}`;
          if(routeEl.innerHTML!==routeHtml) routeEl.innerHTML=routeHtml; }
        const rateEl=card.querySelector('[data-field="rate"]');
        const rateHtml=headlineFor(x);
        if(rateEl && rateEl.innerHTML!==rateHtml) rateEl.innerHTML=rateHtml;
        const cwBtn=card.querySelector("[data-cw]");
        if(cwBtn) cwBtn.className="cwBtn "+(xst==="online"?"online":STATE_CLS[xst]);
        if(cwEnsure(x)) fetchChartHistory(x.name);
        setText(card.querySelector("[data-cw-label]"),
                cwLabel(cwOf(x.name).win));
        const cwMenu=document.querySelector(
          `[data-cw-menu="${CSS.escape(x.name)}"]`);
        if(cwMenu && cwMenu.hidden){
          const title=cwMenu.querySelector(".cwTitle");
          cwMenu.innerHTML=(title?title.outerHTML:
            '<div class="cwTitle">Chart window</div>')+cwMenuHtml(x);
          bindCwOpts(cwMenu); }
        setText(card.querySelector('[data-field="meta"]'), metaFor(x));
        const lf=lossFor(x);
        setText(card.querySelector('[data-field="loss"]'), lf?" · "+lf:"");
        const totEl=card.querySelector('[data-field="totals"]');
        const totHtml="↓ "+bytes(x.rx)+"&nbsp;&nbsp;↑ "+bytes(x.tx);
        if(totEl && totEl.innerHTML!==totHtml) totEl.innerHTML=totHtml;
        const startBtn=card.querySelector("[data-a='start']");
        if(startBtn) startBtn.disabled=BUSY||(x.up&&xst!=="no_reply");
        const stopBtn=card.querySelector("[data-a='stop']");
        if(stopBtn) stopBtn.disabled=BUSY||!x.up;
        if(cwOf(x.name).win==="live")
          spark("spark-"+x.name, HIST[x.name]); // live: redraw in place
        else if(!cwOf(x.name).loading
                && Date.now()-cwOf(x.name).fetched>60000)
          fetchChartHistory(x.name);            // history: refresh /60s
      }
    });
  }
  if(SECTION==="manage"){
    const wd=document.querySelector('[data-field="wdStatus"]');
    if(wd){ wd.className=DATA.watchdog_active?"up":"warn";
      setText(wd,DATA.watchdog_active?"ON":"OFF"); }
    const wt=$("#wdToggle");
    if(wt) setText(wt,DATA.watchdog_active?"Disable timer":"Enable timer");
  }
  document.querySelectorAll('[data-ov="uptime"]').forEach(el=>
setText(el,fmtUptime(s.uptime)));
  updateBusy();
}

/* Terminal: BackPack uses xterm.js over a WebSocket. This panel is one
   stdlib-only file, so it polls the PTY and renders with a small VT
   emulator (cursor moves, erase, SGR colours) — same visible behaviour:
   no double echo, blinking cursor, ANSI colours, key bar, resize. */
const TERM_KEYS=[["Esc","\x1b"],["Tab","\t"],["Ctrl C","\x03"],["Ctrl D","\x04"],
  ["Ctrl L","\x0c"],["↑","\x1b[A"],["↓","\x1b[B"],["←","\x1b[D"],
  ["→","\x1b[C"],["|","|"],["/","/"],["-","-"],["~","~"]];
const TERM_PALETTE={
  dark:["#1f1f1f","#ff5f59","#44d17a","#f5b83d","#5ea1ff","#c68aff","#4fd1e0","#d6d6d6",
        "#6a6a6a","#ff7b75","#6ee79a","#ffd06b","#86b8ff","#d9a8ff","#7ce3ee","#fafafa"],
  light:["#1a1a1a","#c4282b","#1f8a3b","#9a6700","#1f5fbf","#8e3fb8","#0f7c8c","#6b6b6b",
         "#555555","#e0393c","#27a148","#b67d00","#2c74e0","#a64fd6","#1596a8","#0a0a0a"]};
function termColor(c){
  if(c==null) return null;
  if(typeof c==="string") return c;
  const pal=TERM_PALETTE[document.body.dataset.t==="light"?"light":"dark"];
  if(c<16) return pal[c];
  if(c>=232){ const v=8+(c-232)*10; return `rgb(${v},${v},${v})`; }
  const n=c-16, r=Math.floor(n/36), g=Math.floor(n%36/6), b=n%6;
  const f=v=>v?v*40+55:0;
  return `rgb(${f(r)},${f(g)},${f(b)})`;
}
function termStyleCss(st){
  let fg=termColor(st.fg), bg=termColor(st.bg);
  if(st.inv){ const dFg=document.body.dataset.t==="light"?"#0a0a0a":"#fafafa";
    const dBg=document.body.dataset.t==="light"?"#fbfbfb":"#0a0a0a";
    const t=fg||dFg; fg=bg||dBg; bg=t; }
  let css="";
  if(fg) css+="color:"+fg+";";
  if(bg) css+="background:"+bg+";";
  if(st.b) css+="font-weight:700;";
  if(st.d) css+="opacity:.55;";
  if(st.i) css+="font-style:italic;";
  if(st.u) css+="text-decoration:underline;";
  return css;
}
function termResetScreen(){
  TERM.lines=[[]]; TERM.row=0; TERM.col=0; TERM.style={}; TERM.pending="";
  TERM.wrapPending=false;
}
function termLine(r){
  while(TERM.lines.length<=r) TERM.lines.push([]);
  return TERM.lines[r];
}
function termPut(ch){
  if(TERM.wrapPending){ TERM.wrapPending=false; TERM.col=0; TERM.row++; }
  const line=termLine(TERM.row);
  while(line.length<TERM.col) line.push({ch:" ",st:{}});
  line[TERM.col]={ch, st:Object.assign({},TERM.style)};
  TERM.col++;
  if(TERM.cols && TERM.col>=TERM.cols) TERM.wrapPending=true;
  if(TERM.lines.length>5000){
    const drop=TERM.lines.length-5000;
    TERM.lines.splice(0,drop); TERM.row=Math.max(0,TERM.row-drop);
  }
}
function termSgr(params){
  const ps=params.length?params:[0];
  for(let i=0;i<ps.length;i++){
    const n=ps[i], st=TERM.style;
    if(n===0) TERM.style={};
    else if(n===1) st.b=1; else if(n===2) st.d=1;
    else if(n===3) st.i=1; else if(n===4) st.u=1;
    else if(n===7) st.inv=1;
    else if(n===22){ delete st.b; delete st.d; }
    else if(n===23) delete st.i;
    else if(n===24) delete st.u;
    else if(n===27) delete st.inv;
    else if(n>=30&&n<=37) st.fg=n-30;
    else if(n>=90&&n<=97) st.fg=n-90+8;
    else if(n===39) delete st.fg;
    else if(n>=40&&n<=47) st.bg=n-40;
    else if(n>=100&&n<=107) st.bg=n-100+8;
    else if(n===49) delete st.bg;
    else if((n===38||n===48)&&ps[i+1]===5){ st[n===38?"fg":"bg"]=ps[i+2]||0; i+=2; }
    else if((n===38||n===48)&&ps[i+1]===2){
      st[n===38?"fg":"bg"]=`rgb(${Math.min(255,ps[i+2]||0)},${Math.min(255,ps[i+3]||0)},${Math.min(255,ps[i+4]||0)})`; i+=4; }
  }
}
function termCsi(body, final){
  const priv=body.startsWith("?");
  const params=body.replace("?","").split(";").filter(x=>x!=="")
    .map(x=>Math.max(0,Math.min(10000,parseInt(x,10)||0)));
  const n=Math.max(1,Math.min(1000,params[0]||1));
  if(priv) return;
  if(final!=="m") TERM.wrapPending=false;
  switch(final){
    case "m": termSgr(params); break;
    case "K": { const line=termLine(TERM.row), mode=params[0]||0;
      if(mode===0) line.length=Math.min(line.length,TERM.col);
      else if(mode===1) for(let i=0;i<Math.min(TERM.col+1,line.length);i++)
        line[i]={ch:" ",st:{}};
      else TERM.lines[TERM.row]=[]; break; }
    case "J": { const mode=params[0]||0;
      if(mode===2||mode===3){ const r=TERM.row;
        TERM.lines=Array.from({length:r+1},()=>[]); }
      else if(mode===1){ for(let r=0;r<TERM.row;r++) TERM.lines[r]=[];
        const line=termLine(TERM.row);
        for(let i=0;i<Math.min(TERM.col+1,line.length);i++)
          line[i]={ch:" ",st:{}}; }
      else if(mode===0){ termLine(TERM.row).length=
          Math.min(termLine(TERM.row).length,TERM.col);
        TERM.lines.length=TERM.row+1; }
      break; }
    case "@": { const line=termLine(TERM.row);
      while(line.length<TERM.col) line.push({ch:" ",st:{}});
      for(let i=0;i<n;i++) line.splice(TERM.col,0,{ch:" ",st:{}});
      if(TERM.cols) line.length=Math.min(line.length,TERM.cols); break; }
    case "P": termLine(TERM.row).splice(TERM.col,n); break;
    case "X": { const line=termLine(TERM.row);
      for(let i=TERM.col;i<Math.min(TERM.col+n,line.length);i++)
        line[i]={ch:" ",st:{}}; break; }
    case "L": for(let i=0;i<n;i++) TERM.lines.splice(TERM.row,0,[]); break;
    case "M": TERM.lines.splice(TERM.row,n); termLine(TERM.row); break;
    case "S": TERM.lines.splice(0,n); TERM.row=Math.max(0,TERM.row-n);
      termLine(TERM.row); break;
    case "T": for(let i=0;i<n;i++) TERM.lines.splice(TERM.row,0,[]); break;
    case "E": TERM.row+=n; TERM.col=0; termLine(TERM.row); break;
    case "F": TERM.row=Math.max(0,TERM.row-n); TERM.col=0; break;
    case "a": TERM.col=Math.min(1000,TERM.col+n); break;
    case "e": TERM.row+=n; termLine(TERM.row); break;
    case "H": case "f":
      TERM.row=Math.min(10000,Math.max(0,(params[0]||1)-1));
      TERM.col=Math.min(1000,Math.max(0,(params[1]||1)-1)); termLine(TERM.row); break;
    case "A": TERM.row=Math.max(0,TERM.row-n); break;
    case "B": TERM.row+=n; termLine(TERM.row); break;
    case "C": TERM.col=Math.min(1000,TERM.col+n); break;
    case "D": TERM.col=Math.max(0,TERM.col-n); break;
    case "G": TERM.col=Math.min(1000,Math.max(0,n-1)); break;
    case "d": TERM.row=Math.max(0,n-1); termLine(TERM.row); break;
    case "s": TERM.saved={row:TERM.row,col:TERM.col}; break;
    case "u": if(TERM.saved){ TERM.row=TERM.saved.row; TERM.col=TERM.saved.col; } break;
  }
}
function termFeed(text){
  let data=TERM.pending+String(text||""); TERM.pending="";
  for(let i=0;i<data.length;i++){
    const ch=data[i];
    if(ch==="\x1b"){
      const rest=data.slice(i);
      let m;
      if((m=rest.match(/^\x1b\[([0-9;?]*)([ -/]*)([@-~])/))){
        termCsi(m[1],m[3]); i+=m[0].length-1;
      } else if((m=rest.match(/^\x1b[\]PX^_][^\x07\x1b]*(?:\x07|\x1b\\)/))){
        i+=m[0].length-1;                 // OSC/DCS/APC/PM/SOS string: ignore
      } else if((m=rest.match(/^\x1b[()][0-9A-Za-z]/))){
        i+=m[0].length-1;                 // charset select
      } else if(/^\x1b[\]PX^_]/.test(rest) && rest.length<4096 ||
                /^\x1b(\[[0-9;?]*[ -/]*)?$/.test(rest) ||
                rest.length<3 && /^\x1b[\[\]()]*$/.test(rest)){
        TERM.pending=rest; break;          // split sequence: wait for rest
      } else {
        const c=rest[1]||"";
        if(c==="7") TERM.saved={row:TERM.row,col:TERM.col};
        else if(c==="8"&&TERM.saved){ TERM.row=TERM.saved.row; TERM.col=TERM.saved.col; }
        else if(c==="c") termResetScreen();
        else if(c==="D"){ TERM.row++; termLine(TERM.row); }
        else if(c==="E"){ TERM.row++; TERM.col=0; termLine(TERM.row); }
        else if(c==="M") TERM.row=Math.max(0,TERM.row-1);
        TERM.wrapPending=false;
        i+=1;
      }
    }
    else if(ch==="\r"){ TERM.col=0; TERM.wrapPending=false; }
    else if(ch==="\n"){ TERM.row++; TERM.wrapPending=false; termLine(TERM.row); }
    else if(ch==="\b"){ TERM.col=Math.max(0,TERM.col-1); TERM.wrapPending=false; }
    else if(ch==="\t"){ TERM.col+=8-(TERM.col%8); TERM.wrapPending=false; }
    else if(ch>=" " && ch!=="\x7f") termPut(ch);
  }
}
function termHtml(){
  return TERM.lines.map((line,r)=>{
    let html="", run="", runCss=null;
    const flush=()=>{ if(run){ html+=runCss?`<span style="${runCss}">${esc(run)}</span>`:esc(run);
      run=""; } };
    const cells=line.slice();
    if(r===TERM.row) while(cells.length<=TERM.col) cells.push({ch:" ",st:{}});
    cells.forEach((cell,c)=>{
      if(r===TERM.row && c===TERM.col && TERM.open){
        flush(); html+=`<span class="cur">${esc(cell.ch)}</span>`; return; }
      const css=termStyleCss(cell.st||{});
      if(css!==runCss){ flush(); runCss=css; }
      run+=cell.ch;
    });
    flush();
    return html;
  }).join("\n");
}
function termSize(){
  const out=$("#termOut");
  const w=out?out.clientWidth:900, h=out?out.clientHeight:520;
  return {cols:Math.max(20,Math.floor((w-8)/(TERM.font*0.62))),
          rows:Math.max(5,Math.floor(h/(TERM.font*1.18)))};
}
function paintTerm(){
  const out=$("#termOut"); if(!out) return;
  const nearBottom=out.scrollHeight-out.scrollTop-out.clientHeight<80;
  out.innerHTML=termHtml();
  if(nearBottom) out.scrollTop=out.scrollHeight;
  const pill=$("#termPill"), win=$("#termWin"), closed=$("#termClosed");
  const label={connecting:"Connecting…",open:"Connected",
               closed:"Shell exited",idle:"Not open"}[TERM.phase]||"Not open";
  if(pill){ pill.textContent=label;
    pill.className="termPill"+(TERM.phase==="open"?" open":
      TERM.phase==="connecting"?" connecting":
      TERM.phase==="closed"?" closed":""); }
  if(win) win.className="termWin"+(TERM.phase==="open"?" open":
    TERM.phase==="connecting"?" connecting":
    TERM.phase==="closed"?" closed":"");
  const wrap=$("#termWrap");
  if(wrap) wrap.classList.toggle("fakeFull", !!TERM.fakeFull);
  document.body.classList.toggle("termFakeFull",
    !!TERM.fakeFull && SECTION==="terminal");
  syncTermFullBtn();
  if(closed) closed.hidden=TERM.phase!=="idle";
}
function stopTermPoll(){
  if(TERM.poll){ clearInterval(TERM.poll); TERM.poll=null; }
}
async function pollTerm(){
  if(!TERM.open || SECTION!=="terminal" || document.hidden) return;
  if(TERM.pollBusy){ TERM.pollAgain=true; return; }  // never fetch twice:
  TERM.pollBusy=true;                                 // same offset twice
  try{                                                // would echo twice
    do{
      TERM.pollAgain=false;
      const since=TERM.offset;
      const r=await api("terminal/output?since="+since);
      if(r.reset && since>0 && r.offset<since) termResetScreen();
      if(r.offset>=since){
        TERM.offset=r.offset;
        if(r.output){ termFeed(r.output); paintTerm(); }
      }
      if(!r.alive && TERM.open){
        TERM.open=false; TERM.phase="closed"; stopTermPoll();
        termFeed("\r\n\x1b[2m[the shell exited]\x1b[0m\r\n"); paintTerm();
        break;
      }
    }while(TERM.pollAgain && TERM.open && SECTION==="terminal");
  }catch(e){ if(e.message!=="unauthorized") toast(e.message,true); }
  finally{ TERM.pollBusy=false; }
}
function startTermPoll(){
  stopTermPoll();
  if(TERM.open && SECTION==="terminal"){
    pollTerm();
    TERM.poll=setInterval(pollTerm,200);
  }
}
function sendTerm(data){
  if(!TERM.open || !data) return;
  TERM.sendBuf+=data;                       // one ordered buffer: chars
  if(TERM.sendTimer) return;                // typed within 30ms go in a
  TERM.sendTimer=setTimeout(flushTerm,30);  // single POST, in order
}
function flushTerm(){
  TERM.sendTimer=null;
  const data=TERM.sendBuf; TERM.sendBuf="";
  if(!data || !TERM.open) return;
  TERM.sendChain=TERM.sendChain.then(()=>post("terminal/input",{data}))
    .then(()=>pollTerm())
    .catch(e=>{ if(e.message!=="unauthorized") toast(e.message,true); });
}
/* PTY resize only when columns change (rotation, font, fullscreen).
   iOS keyboard open/close changes height only — resizing then makes
   bash redraw the prompt over itself, so height-only changes are
   ignored. Debounced 300ms. */
function scheduleTermResize(force){
  clearTimeout(TERM.resizeTimer);
  TERM.resizeTimer=setTimeout(()=>{
    if(!TERM.open || SECTION!=="terminal") return;
    const sz=termSize();
    if(!force && sz.cols===TERM.lastCols) return;
    if(sz.cols===TERM.lastCols && sz.rows===TERM.lastRows) return;
    TERM.lastCols=sz.cols; TERM.lastRows=sz.rows; TERM.cols=sz.cols;
    post("terminal/resize",sz).catch(()=>{});
  },300);
}
async function openTerm(newShell, wantFocus){
  if(TERM.opening) return;
  TERM.opening=true;
  const wasOpen=TERM.open, prevPhase=TERM.phase;
  TERM.phase="connecting"; paintTerm();
  try{
    const sz=termSize();
    await post("terminal/open",Object.assign(sz,{new:!!newShell}), 20000);
    TERM.lastCols=sz.cols; TERM.lastRows=sz.rows; TERM.cols=sz.cols;
    TERM.open=true; TERM.phase="open"; TERM.offset=0; termResetScreen();
    paintTerm(); startTermPoll();
    const input=$("#termInput");
    if(input && wantFocus) input.focus({preventScroll:true});
  }catch(e){
    // New-shell failure: old shell was closed server-side if force_new
    // reached it, so restore honestly to closed/idle; a plain open
    // failure keeps the previous state.
    if(newShell){ TERM.open=false; TERM.phase=wasOpen?"closed":"idle"; }
    else { TERM.open=wasOpen; TERM.phase=prevPhase; }
    paintTerm(); toast(e.message,true);
  }finally{ TERM.opening=false; }
}
/* Toolbar / key-bar taps must not steal focus from the hidden textarea:
   tapping a button blurred it, iOS dropped the keyboard, the layout
   shifted under the finger and the click often missed entirely (trash
   and fullscreen "didn't work"), then onclick refocus popped the
   keyboard back up. So: pointerdown is preventDefault-ed (focus and
   keyboard state stay exactly as they were), the action runs once on
   pointerup, and the click that follows is suppressed. Plain click
   still works for mouse/keyboard users who never fire pointer events
   with a tap. A drag (scrolling the key bar) cancels via pointercancel
   or movement, so the bar still scrolls sideways. */
function termRefocus(){
  const input=$("#termInput");
  if(input && TERM.open && TERM.hadFocus &&
     document.activeElement!==input)
    input.focus({preventScroll:true});
}
function bindTermBtn(el, fn){
  if(!el) return;
  let start=null, suppressUntil=0;
  el.addEventListener("pointerdown",e=>{
    e.preventDefault();                 // keep textarea focus/keyboard
    start={x:e.clientX, y:e.clientY, id:e.pointerId, at:Date.now()};
  });
  el.addEventListener("pointerup",e=>{
    if(!start || e.pointerId!==start.id) return;
    const moved=Math.hypot(e.clientX-start.x, e.clientY-start.y);
    const held=Date.now()-start.at;
    start=null;
    if(moved>14 || held>800) return;    // scroll / long-press, not a tap
    e.preventDefault();
    suppressUntil=Date.now()+700;       // swallow the synthetic click
    fn(); termRefocus();
  });
  el.addEventListener("pointercancel",()=>{ start=null; });
  el.addEventListener("click",e=>{
    if(Date.now()<suppressUntil){ e.preventDefault(); return; }
    fn(); termRefocus();
  });
}
function setTermFakeFull(on){
  TERM.fakeFull=!!on;
  paintTerm();
  scheduleTermResize(true);             // cols/rows for the new size
}
function toggleTermFull(){
  const wrap=$("#termWrap"); if(!wrap) return;
  if(TERM.fakeFull){ setTermFakeFull(false); return; }
  if(document.fullscreenElement){ document.exitFullscreen(); return; }
  /* iPhone Safari: no element.requestFullscreen at all — go straight
     to the CSS fake-fullscreen. Where real fullscreen exists
     (desktop/Android) use it, falling back to fake on rejection. */
  if(wrap.requestFullscreen){
    const p=wrap.requestFullscreen();
    if(p && p.catch) p.catch(()=>setTermFakeFull(true));
  } else setTermFakeFull(true);
}
function clearTerm(){
  /* Clear screen + scrollback locally, keeping the current line
     (prompt + anything typed) and cursor column. Instant and works
     whether the shell is at a prompt or a program is running; the
     next shell output simply continues from the kept line. */
  const line=termLine(TERM.row).slice(), col=TERM.col;
  TERM.lines=[line]; TERM.row=0; TERM.col=col;
  TERM.wrapPending=false; TERM.pending="";
  paintTerm();
  const out=$("#termOut");
  if(out) out.scrollTop=out.scrollHeight;
}
function bindTerminal(){
  paintTerm();
  const input=$("#termInput"), body=$("#termBody");
  if(input){
    input.addEventListener("focus",()=>{ TERM.hadFocus=true; });
    input.addEventListener("blur",()=>{ TERM.hadFocus=false; });
    TERM.hadFocus=document.activeElement===input;
  }
  bindTermBtn($("#termOpen"),()=>openTerm(false,true));
  bindTermBtn($("#termNew"),()=>openTerm(true,TERM.hadFocus));
  bindTermBtn($("#termClear"),clearTerm);
  bindTermBtn($("#termFull"),toggleTermFull);
  const setFont=d=>{ TERM.font=Math.min(20,Math.max(10,TERM.font+d));
    try{ localStorage.setItem("wgm_term_font",String(TERM.font)); }catch(e){}
    const out=$("#termOut"); if(out) out.style.fontSize=TERM.font+"px";
    if(TERM.open) scheduleTermResize(true); };
  bindTermBtn($("#termFontDown"),()=>setFont(-1));
  bindTermBtn($("#termFontUp"),()=>setFont(1));
  document.querySelectorAll("#termKeys button").forEach(b=>
    bindTermBtn(b,()=>sendTerm(TERM_KEYS[Number(b.dataset.ki)][1])));
  if(body) body.addEventListener("click",e=>{
    if(TERM.open && e.target.id!=="termOpen" && input) input.focus(); });
  if(input){
    /* Sentinel: hidden textarea is NEVER empty. iOS Safari fires no
       beforeinput/input delete event when backspacing an empty field —
       that was the "backspace doesn't remove" bug (typed text lives in
       the shell, not the textarea, which we kept resetting to "").
       Keeping one space with the cursor after it makes every backspace
       tap shrink the value, so deleteContentBackward / input-shrink /
       keydown all become detectable. Restored after every event. */
    const SENT=" ";
    const resetInput=()=>{
      if(input.value!==SENT) input.value=SENT;
      try{ input.setSelectionRange(SENT.length,SENT.length); }catch(e){}
    };
    /* Exactly one DEL per tap: keydown + beforeinput + input can all
       fire for the same press within a few ms; dedupe only that window
       so rapid taps and hold-to-repeat (50ms+) still delete. */
    const sendBackspace=()=>{
      const now=Date.now();
      if(now-(TERM.lastBs||0)<25) return;
      TERM.lastBs=now;
      sendTerm("\x7f");
    };
    resetInput();
    input.addEventListener("focus",resetInput);
    input.addEventListener("click",resetInput);
    /* Printable text: beforeinput. Special keys: keydown. Backspace:
       whichever of keydown/beforeinput/input fires first (deduped). */
    input.addEventListener("keydown",e=>{
      if(e.key==="Escape" && TERM.fakeFull){
        e.preventDefault(); setTermFakeFull(false); termRefocus(); return; }
      if(!TERM.open) return;
      if(e.key==="Backspace" || e.keyCode===8 || e.which===8){
        e.preventDefault(); sendBackspace(); resetInput(); return; }
      const named={Enter:"\r",Tab:"\t",Escape:"\x1b",
        ArrowUp:"\x1b[A",ArrowDown:"\x1b[B",ArrowRight:"\x1b[C",
        ArrowLeft:"\x1b[D",Home:"\x1b[H",End:"\x1b[F",
        Delete:"\x1b[3~",PageUp:"\x1b[5~",PageDown:"\x1b[6~"};
      let data=null;
      if(e.ctrlKey && e.key.length===1)
        data=String.fromCharCode(e.key.toUpperCase().charCodeAt(0)-64);
      else if(named[e.key]) data=named[e.key];
      else if(e.altKey && e.key.length===1) data="\x1b"+e.key;
      if(data!==null){
        e.preventDefault();
        TERM.lastSpecial={data, at:Date.now()};
        sendTerm(data);
      }
      resetInput();
    });
    input.addEventListener("beforeinput",e=>{
      if(!TERM.open){ e.preventDefault(); resetInput(); return; }
      if(e.isComposing || TERM.composing) return;   // compositionend sends
      if(e.inputType==="deleteContentBackward" ||
         e.inputType==="deleteContent"){
        e.preventDefault(); sendBackspace(); resetInput(); return; }
      let data=null;
      if(e.inputType==="insertText" || e.inputType==="insertReplacementText")
        data=e.data;
      else if(e.inputType==="insertLineBreak" ||
              e.inputType==="insertParagraph") data="\r";
      else if(e.inputType==="deleteContentForward") data="\x1b[3~";
      else if(e.inputType==="deleteWordBackward") data="\x17";
      else if(e.inputType==="insertFromPaste" && e.dataTransfer)
        data=e.dataTransfer.getData("text");
      if(data){
        e.preventDefault();
        const sp=TERM.lastSpecial;   // Enter already sent from keydown
        if(!(sp && sp.data===data && Date.now()-sp.at<200)){
          TERM.lastBefore={data, at:Date.now()};
          sendTerm(data);
        }
      }
      resetInput();
    });
    input.addEventListener("input",e=>{
      /* Fallback when beforeinput did not run / was not cancelable:
         sentinel shrink = backspace; extra chars = typed text. */
      if(TERM.composing || e.isComposing) return;
      const v=input.value;
      if(v===SENT) return;             // beforeinput already handled it
      resetInput();
      if(!TERM.open) return;
      if(v.length<SENT.length){ sendBackspace(); return; }
      let ins=v;
      if(v.startsWith(SENT)) ins=v.slice(SENT.length);
      else if(v.endsWith(SENT)) ins=v.slice(0,-SENT.length);
      if(!ins) return;
      const lb=TERM.lastBefore;
      if(lb && lb.data===ins && Date.now()-lb.at<50) return;
      sendTerm(ins.replace(/\n/g,"\r"));
    });
    input.addEventListener("compositionstart",()=>{ TERM.composing=true; });
    input.addEventListener("compositionend",e=>{
      TERM.composing=false; resetInput();
      if(TERM.open && e.data) sendTerm(e.data);
    });
    input.addEventListener("paste",e=>{
      if(!TERM.open) return;
      e.preventDefault();
      const text=(e.clipboardData||window.clipboardData).getData("text");
      TERM.lastBefore={data:text, at:Date.now()};
      sendTerm(text); resetInput();
    });
  }
  if(body && window.ResizeObserver){
    if(TERM.ro) TERM.ro.disconnect();   // bindTerminal runs per render;
    TERM.ro=new ResizeObserver(()=>scheduleTermResize(false));
    TERM.ro.observe(body);              // height-only (keyboard) ignored
  }
  if(TERM.open) startTermPoll();
}
window.addEventListener("resize",()=>scheduleTermResize(false));
window.addEventListener("orientationchange",()=>scheduleTermResize(true));
document.addEventListener("fullscreenchange",()=>{
  syncTermFullBtn(); scheduleTermResize(true); });
document.addEventListener("webkitfullscreenchange",()=>{
  syncTermFullBtn(); scheduleTermResize(true); });
/* Code block with a copy button pinned to its bottom-right corner. */
function codeBlock(text, style){
  return `<div class="codeWrap"${style?` style="${style}"`:""}><pre>${esc(text)}</pre>`+
    `<button class="copyBtn" data-copy aria-label="Copy" title="Copy">Copy</button></div>`;
}
function copyFeedback(btn, ok, selected){
  if(btn){
    if(!btn.dataset.label) btn.dataset.label = btn.textContent.trim() || "Copy";
    btn.classList.toggle("ok", ok);
    btn.innerHTML = ok ? IC.check + "<span>Copied</span>" : esc(btn.dataset.label);
    clearTimeout(btn._copyT);
    btn._copyT=setTimeout(()=>{ btn.classList.remove("ok");
      btn.textContent=btn.dataset.label; }, 1600);
  }
  toast(ok ? "Copied" : selected ? "Text selected — tap Copy" :
    "Copy failed — long-press the text to copy it", !ok);
}
/* Synchronous copy for iOS Safari on HTTP (non-secure context). Must run
   inside the tap handler: any await first loses user-gesture activation.
   The helper textarea goes INSIDE the open <dialog> — a modal dialog is in
   the top layer, so a textarea appended to <body> sits behind it and iOS
   refuses to focus/select it (that was the "Copy failed" bug). */
function copySync(text, btn, pre){
  const host=(btn && btn.closest("dialog")) || document.body;
  const ta=document.createElement("textarea");
  ta.value=text;
  ta.setAttribute("readonly","");
  ta.contentEditable="true"; /* iOS: lets readonly field be selected */
  ta.style.cssText="position:fixed;top:50%;left:50%;width:2px;height:2px;"+
    "padding:0;border:0;opacity:0;font-size:16px";
  host.appendChild(ta);
  let ok=false;
  try{
    ta.focus({preventScroll:true});
    ta.select();
    ta.setSelectionRange(0, text.length);
    ok=document.execCommand("copy");
  }catch(e){ ok=false; }
  ta.remove();
  if(ok){
    if(window.getSelection) window.getSelection().removeAllRanges();
    if(btn) btn.focus({preventScroll:true});
    return true;
  }
  /* Second chance: select the visible <pre> itself and copy that. */
  if(pre){
    try{
      const range=document.createRange(); range.selectNodeContents(pre);
      const sel=window.getSelection();
      sel.removeAllRanges(); sel.addRange(range);
      if(document.execCommand("copy")){
        sel.removeAllRanges();
        if(btn) btn.focus({preventScroll:true});
        return true;
      }
      return "selected"; /* leave selection: iOS callout offers Copy */
    }catch(e){}
  }
  return false;
}
function copyText(text, btn){
  const pre=btn ? btn.closest(".codeWrap")?.querySelector("pre") : null;
  if(window.isSecureContext && navigator.clipboard && navigator.clipboard.writeText){
    navigator.clipboard.writeText(text).then(
      ()=>copyFeedback(btn, true),
      ()=>{ const r=copySync(text, btn, pre);
            copyFeedback(btn, r===true, r==="selected"); });
    return;
  }
  const r=copySync(text, btn, pre); /* sync, inside the tap */
  copyFeedback(btn, r===true, r==="selected");
}
/* Portal menus: chart-window + tunnel ⋯ menus are moved to <body> and
   fixed-positioned, so card overflow:hidden can never clip them. */
let PORTAL=null;   // {el, anchor, home}
function menuPos(a,w,h,vw,vh){
  const M=12, GAP=8;
  const left=Math.max(M, Math.min(a.right-w, vw-M-w));
  const below=vh-M-(a.bottom+GAP), above=a.top-GAP-M;
  const flip=h>below && above>below;
  const maxH=Math.max(80, Math.min(h, flip?above:below));
  const top=flip ? Math.max(M, a.top-GAP-maxH) : a.bottom+GAP;
  return {left, top, maxH, flip};
}
function closePortalMenu(restoreFocus){
  if(PORTAL){
    const {el,home,anchor}=PORTAL; PORTAL=null;
    if(anchor) anchor.setAttribute("aria-expanded","false");
    if(restoreFocus && anchor && anchor.isConnected) anchor.focus();
    el.hidden=true; el.classList.remove("portal");
    el.style.left=el.style.top=el.style.maxHeight="";
    el.style.transformOrigin=""; el.style.animation="";
    if(home && home.isConnected) home.appendChild(el); else el.remove();
  }
  document.querySelectorAll(".cwMenu,.menu").forEach(x=>x.hidden=true);
}
function openPortalMenu(el,anchor){
  closePortalMenu();
  const home=el.parentNode;
  document.body.appendChild(el);
  el.classList.add("portal"); el.hidden=false;
  el.style.left="0px"; el.style.top="0px"; el.style.maxHeight="";
  const r=el.getBoundingClientRect(), a=anchor.getBoundingClientRect();
  const pos=menuPos(a,r.width,r.height,window.innerWidth,window.innerHeight);
  el.style.left=pos.left+"px"; el.style.top=pos.top+"px";
  el.style.maxHeight=pos.maxH+"px";
  el.style.transformOrigin=pos.flip?"bottom right":"top right";
  el.style.animation="none"; void el.offsetWidth; el.style.animation="";
  anchor.setAttribute("aria-expanded","true");
  PORTAL={el,anchor,home};
}
function togglePortalMenu(el,anchor){
  if(PORTAL && PORTAL.el===el) closePortalMenu();
  else openPortalMenu(el,anchor);
}
window.addEventListener("resize", ()=>closePortalMenu());
document.addEventListener("scroll", e=>{
  if(PORTAL && !PORTAL.el.contains(e.target)) closePortalMenu();
}, true);
function dialog(title, html, wide){
  DLG_GEN++; DLG_OPENER=document.activeElement;
  $("#dlg").classList.toggle("wide", !!wide);
  $("#dlgBody").innerHTML = `<div class="dh"><span class="ttl" id="dlgTitle">${esc(title)}</span>
    <button class="x" onclick="document.getElementById('dlg').close()" aria-label="Close">
    <svg width="15" height="15" viewBox="0 0 24 24"><path d="M18 6L6 18M6 6l12 12"/></svg></button></div>
    <div class="dbody">${html}</div>`;
  document.querySelectorAll("#dlgBody [data-copy]").forEach(b => b.onclick = () => {
    const pre=b.closest(".codeWrap")?.querySelector("pre");
    if(pre) copyText(pre.textContent, b); });
  const d=$("#dlg"); if(!d.open) d.showModal();
  return DLG_GEN;
}
document.addEventListener("DOMContentLoaded", ()=>{
  const d=document.getElementById("dlg");
  if(d) d.addEventListener("close", ()=>{
    DLG_GEN++;
    const t=document.getElementById("toast");
    if(t && t.parentNode!==document.body) document.body.appendChild(t);
    if(DLG_OPENER && DLG_OPENER.isConnected) DLG_OPENER.focus();
    DLG_OPENER=null;
  });
});
/* Tunnel logs modal, BackPack layout: badge header, All/Warnings/Errors
   tabs, Live/Pause, Copy for report, diagnosis banner, log rows, footer. */
async function logsDialog(name){
  const gen=++DLG_GEN; DLG_OPENER=document.activeElement;
  const t0=(DATA && DATA.tunnels.find(x=>x.name===name)) || {};
  let entries=[], cursor=0, filter="all", following=true, diag=null,
      diagOff=false, tun=t0, timer=null;
  const keyOf=e=>(e.ts||"")+"|"+e.level+"|"+e.msg;
  const seen=new Set();
  const d=$("#dlg"); d.classList.add("wide");
  $("#dlgBody").innerHTML = `
    <div class="dh"><span class="cc">${esc((t0.country||"??").toUpperCase())}</span>
      <span class="ttl2"><b id="dlgTitle">${esc(name)}</b>
      <small>${esc(t0.flag||"")} ${esc((t0.country||"").toUpperCase())} · ${esc(t0.endpoint||"")} · WireGuard</small></span>
      <button class="x" id="logX" aria-label="Close">
      <svg width="15" height="15" viewBox="0 0 24 24"><path d="M18 6L6 18M6 6l12 12"/></svg></button></div>
    <div class="dbody">
      <div class="logSeg" role="tablist" aria-label="Log filter">
        ${[["all","All"],["warn","Warnings"],["error","Errors"]].map(([v,l])=>
          `<button data-lf="${v}" role="tab" aria-selected="${v==="all"}"
             class="${v==="all"?"on":""}">${l}<span class="n" data-ln="${v}"></span></button>`).join("")}
      </div>
      <div class="logBar">
        <span class="logLive" id="logLive"><i></i><span>Live</span></span>
        <button id="logPause">Pause</button>
        <button id="logCopy">Copy for report</button>
      </div>
      <div id="logDiag"></div>
      <div class="logList" id="logList"><div class="logEmpty">Loading logs…</div></div>
      <div class="logFoot"><span class="cnt" id="logCnt"></span>
        <button id="logDl">Download</button>
        <button id="logClose">Close</button></div>
    </div>`;
  if(!d.open) d.showModal();
  const list=$("#logList");
  const visible=()=>entries.filter(e=>filter==="all"||e.level===filter);
  const fmtTs=ts=>ts?new Date(ts*1000).toTimeString().slice(0,8):"--:--:--";
  function drawDiag(){
    const host=$("#logDiag"); if(!host) return;
    if(!diag || diagOff){ host.innerHTML=""; return; }
    host.innerHTML=`<div class="diag">
      <div class="dt"><svg viewBox="0 0 24 24"><path d="M12 4L2.5 20h19z"/><path d="M12 10v4M12 17.2h.01"/></svg>
      ${esc(diag.title)}</div>
      <p>${esc(diag.detail)}</p><div class="ddiv"></div>
      <p><b>What to do:</b> ${esc(diag.advice)}</p>
      <button class="dx" id="diagX" aria-label="Dismiss diagnosis">
      <svg width="13" height="13" viewBox="0 0 24 24"><path d="M18 6L6 18M6 6l12 12"/></svg></button></div>`;
    $("#diagX").onclick=()=>{ diagOff=true; drawDiag(); };
  }
  let lastDrawSig="", lastDrawCount=0, lastFilter="";
  const rowHtml=e=>`<div class="logRow"><span class="lt">${fmtTs(e.ts)}</span>
       <span class="ll ${esc(e.level)}">${esc(e.level)}</span>
       <span class="lm">${esc(e.msg)}</span></div>`;
  function draw(scroll){
    const vis=visible();
    const sig=filter+"|"+vis.length+"|"+(vis.length?keyOf(vis[vis.length-1]):"");
    if(sig!==lastDrawSig){
      if(vis.length && filter===lastFilter && lastDrawCount>0
         && vis.length>lastDrawCount
         && list.querySelectorAll(".logRow").length===lastDrawCount){
        list.insertAdjacentHTML("beforeend",
          vis.slice(lastDrawCount).map(rowHtml).join(""));
      } else {
        list.innerHTML = vis.length ? vis.map(rowHtml).join("")
          : `<div class="logEmpty">${entries.length
              ? "No "+(filter==="warn"?"warnings":filter==="error"?"errors":"entries")+" in the last "+entries.length+" lines."
              : "No journal entries for this tunnel yet."}</div>`;
      }
      lastDrawSig=sig; lastDrawCount=vis.length; lastFilter=filter;
    }
    [["all",entries.length],
     ["warn",entries.filter(e=>e.level==="warn").length],
     ["error",entries.filter(e=>e.level==="error").length]
    ].forEach(([v,n])=>{ const el=document.querySelector(`[data-ln="${v}"]`);
      if(el) el.textContent=n||""; });
    $("#logCnt").textContent =
      entries.length+" lines · "+(following?"following":"paused");
    if(scroll) list.scrollTop=list.scrollHeight;
  }
  function merge(rows){
    let added=0;
    (rows||[]).forEach(e=>{ const k=keyOf(e);
      if(!seen.has(k)){ seen.add(k); entries.push(e); added++; } });
    entries.sort((a,b)=>(a.ts||0)-(b.ts||0));
    if(entries.length>150){ entries=entries.slice(-150);
      seen.clear(); entries.forEach(e=>seen.add(keyOf(e))); }
    return added;
  }
  let pollBusy=false;
  async function poll(first){
    if(!d.open || gen!==DLG_GEN){ clearInterval(timer); return; }
    if(pollBusy) return;
    pollBusy=true;
    try{
      const r=await api("logs?name="+encodeURIComponent(name)+
        (first?"":"&since="+cursor));
      if(!d.open || gen!==DLG_GEN) return;
      if(r.tunnel) tun=Object.assign({}, tun, r.tunnel);
      if(r.diagnosis!==undefined) diag=r.diagnosis;
      if(r.cursor) cursor=Math.max(cursor, r.cursor);
      const added=merge(r.entries);
      drawDiag();
      if(first || added) draw(following);
      else draw(false);
    }catch(e){ if(first && d.open && gen===DLG_GEN){ list.innerHTML=
      `<div class="logEmpty">Could not load logs: ${esc(e.message)}</div>`; } }
    finally{ pollBusy=false; }
  }
  document.querySelectorAll("[data-lf]").forEach(b=>b.onclick=()=>{
    filter=b.dataset.lf;
    document.querySelectorAll("[data-lf]").forEach(x=>{
      x.classList.toggle("on", x===b);
      x.setAttribute("aria-selected", x===b); });
    draw(true); });
  const pauseBtn=$("#logPause");
  pauseBtn.onclick=()=>{
    following=!following;
    pauseBtn.textContent=following?"Pause":"Resume";
    const live=$("#logLive");
    live.classList.toggle("paused", !following);
    live.querySelector("span").textContent=following?"Live":"Paused";
    draw(following); };
  const reportText=()=>{
    const p=pingOf(tun);
    const head=[`Outbound tunnel report: ${name}`,
      `Endpoint: ${tun.endpoint||"?"} (${(tun.country||"").toUpperCase()}) · WireGuard`,
      `State: ${STATE_LABEL[stateOf(tun)]} · handshake ${age(tun.handshake_age)}`+
        (p.ms!=null?` · ping ${Math.round(p.ms)} ms`:"")+
        (p.loss?` · ${Math.round(p.loss)}% loss`:""),
      diag?`Diagnosis: ${diag.title} — ${diag.advice}`:"",
      `Logs (${filter}, ${visible().length} lines):`].filter(Boolean);
    return head.join("\n")+"\n"+visible().map(e=>
      `${fmtTs(e.ts)} ${e.level.toUpperCase().padEnd(5)} ${e.msg}`).join("\n");
  };
  $("#logCopy").onclick=e=>copyText(reportText(), e.currentTarget);
  $("#logDl").onclick=()=>{
    const text=entries.map(e=>
      `${fmtTs(e.ts)} ${e.level.toUpperCase().padEnd(5)} ${e.msg}`).join("\n")+"\n";
    const a=document.createElement("a");
    a.href=URL.createObjectURL(new Blob([text],{type:"text/plain"}));
    a.download=name+".log"; document.body.appendChild(a); a.click();
    setTimeout(()=>{ URL.revokeObjectURL(a.href); a.remove(); }, 400);
    toast("Downloaded "+name+".log"); };
  const close=()=>{ clearInterval(timer); d.close(); };
  $("#logX").onclick=close; $("#logClose").onclick=close;
  d.addEventListener("close", ()=>clearInterval(timer), {once:true});
  await poll(true);
  if(!d.open || gen!==DLG_GEN) return;   // closed before load finished
  timer=setInterval(()=>{ if(following && !document.hidden) poll(false); }, 2000);
}
/* Liquid Glass .conf upload zone, shared by Add tunnel + Replace.
   Whole zone tappable (hidden native input); selected file shows name,
   size, accent check and a remove button; drag-drop on desktop. */
const UP_SVG='<svg viewBox="0 0 24 24"><path d="M21 15v4a2 2 0 01-2 2H5a2 2 0 01-2-2v-4"/><path d="M17 8l-5-5-5 5"/><path d="M12 3v12"/></svg>';
const UP_FILE_SVG='<svg viewBox="0 0 24 24"><path d="M14 3H7a2 2 0 00-2 2v14a2 2 0 002 2h10a2 2 0 002-2V8z"/><path d="M14 3v5h5"/><path d="M9 13h6M9 17h4"/></svg>';
function placeholderConf(txt){
  return /^\s*(PrivateKey|PublicKey|Address|PresharedKey)\s*=\s*\.{2,}\s*$/mi.test(txt||"")
    || /^\s*Endpoint\s*=\s*host:port\s*$/mi.test(txt||""); }
function uploadHtml(id){
  return `<div class="upZone" id="${id}Zone" role="button" tabindex="0"
      aria-label="Upload .conf file">
    <input type="file" id="${id}" accept="*/*" hidden>
    <span class="upIc">${UP_SVG}</span>
    <span class="upTx"><b class="upTitle">Upload .conf file</b>
    <small class="upSub">Tap to choose from Files</small></span>
    <span class="upCheck" hidden><svg viewBox="0 0 24 24"><path d="M4 12.5l5.5 5.5L20 7"/></svg></span>
    <button type="button" class="upX" hidden aria-label="Remove file">
      <svg viewBox="0 0 24 24"><path d="M18 6L6 18M6 6l12 12"/></svg></button>
  </div><div class="upErr" id="${id}Err" role="alert" hidden></div>`;
}
function bindUpload(id, onLoad, onClear, initial){
  const zone=document.getElementById(id+"Zone"), inp=document.getElementById(id),
        err=document.getElementById(id+"Err");
  if(!zone||!inp) return null;
  const ic=zone.querySelector(".upIc"), title=zone.querySelector(".upTitle"),
        sub=zone.querySelector(".upSub"), check=zone.querySelector(".upCheck"),
        x=zone.querySelector(".upX");
  const paintDefault=()=>{ zone.classList.remove("has","err","drag");
    ic.innerHTML=UP_SVG; title.textContent="Upload .conf file";
    sub.textContent="Tap to choose from Files";
    check.hidden=true; x.hidden=true; err.hidden=true; err.textContent=""; };
  const paintFile=f=>{ zone.classList.add("has"); zone.classList.remove("err","drag");
    ic.innerHTML=UP_FILE_SVG; title.textContent=f.name;
    sub.textContent=bytes(f.size)+" · loaded below — tap to replace";
    check.hidden=false; x.hidden=false; err.hidden=true; err.textContent=""; };
  const paintError=m=>{ paintDefault(); zone.classList.add("err");
    err.textContent=m; err.hidden=false; };
  if(initial) paintFile(initial);
  let upToken=0;
  const handle=async f=>{
    const token=++upToken;
    if(!f) return;
    if(f.size>262144){ inp.value="";
      paintError("That file is too large for a .conf ("+bytes(f.size)+") — choose the WireGuard config file.");
      return; }
    try{
      const txt=await f.text();
      if(token!==upToken) return;   // superseded/cleared while reading
      if(!txt.trim()){ inp.value="";
        paintError("“"+f.name+"” is empty — choose a WireGuard .conf with contents."); return; }
      if(!/PrivateKey\s*=/.test(txt)||!/PublicKey\s*=/.test(txt)||!/Endpoint\s*=/.test(txt)){ inp.value="";
        paintError("“"+f.name+"” does not look like a WireGuard .conf — it needs PrivateKey, PublicKey and Endpoint."); return; }
      if(placeholderConf(txt)){ inp.value="";
        paintError("That file still has placeholder values (…) — choose your real WireGuard .conf."); return; }
      paintFile(f); onLoad(txt, f);
    }catch(e){ inp.value="";
      paintError("Could not read “"+f.name+"” — try choosing it again."); }
  };
  zone.onclick=e=>{ if(e.target.closest(".upX")) return; inp.click(); };
  zone.onkeydown=e=>{ if(e.key==="Enter"||e.key===" "){ e.preventDefault(); inp.click(); } };
  inp.onchange=()=>handle(inp.files[0]);
  x.onclick=e=>{ e.stopPropagation(); upToken++; inp.value=""; paintDefault(); onClear(); };
  x.onkeydown=e=>{ e.stopPropagation(); };
  ["dragenter","dragover"].forEach(ev=>zone.addEventListener(ev,e=>{
    e.preventDefault(); zone.classList.add("drag"); }));
  ["dragleave","dragend"].forEach(ev=>zone.addEventListener(ev,e=>{
    e.preventDefault(); zone.classList.remove("drag"); }));
  zone.addEventListener("drop",e=>{ e.preventDefault();
    zone.classList.remove("drag");
    const f=e.dataTransfer && e.dataTransfer.files && e.dataTransfer.files[0];
    if(f) handle(f); });
  return { reset:paintDefault, paintFile, paintError };
}
function addDialog(){
  let step=1, name="", conf="", upMeta=null, upText=null;
  const stepsHtml=()=>`<div class="steps">${["Paste config","Name","Review"].map((l,i)=>{
    const n=i+1, cls=n<step?"done":n===step?"on":"";
    return `${i?'<span class="sln"></span>':""}<span class="stp ${cls}"><i>${n<step?"✓":n}</i>${l}</span>`;
  }).join("")}</div>`;
  const field=(k)=>{ const m=conf.match(new RegExp("^\\s*"+k+"\\s*=\\s*(.+)$","mi"));
    return m?m[1].trim():"—"; };
  function draw(){
    let body="";
    if(step===1) body=`<div class="optCard sel"><b>WireGuard config</b>
      <p>Paste the .conf from your provider. The panel writes the fail-closed
      config exactly like Outbound — duplicate PrivateKeys are refused and
      the first free fwmark/table is assigned.</p>
      <div class="route"><b>SERVER</b> ${esc(DATA.system.server_ip)} <span>→</span> endpoint from config</div></div>
      <label for="addConf">Paste the WireGuard .conf contents</label>
      <textarea id="addConf" placeholder="[Interface]&#10;PrivateKey = ...&#10;Address = ...&#10;&#10;[Peer]&#10;PublicKey = ...&#10;Endpoint = host:port">${esc(conf)}</textarea>
      <label for="addFile">…or upload a .conf file</label>
      ${uploadHtml("addFile")}`;
    else if(step===2) body=`<div class="optCard sel"><b>Interface name</b>
      <p>Max 15 chars: letters, numbers, - and _. This becomes the interface
      name and the Xray outbound tag.</p></div>
      <label for="addName">Interface name</label>
      <input id="addName" maxlength="15" placeholder="e.g. de-frankfurt" value="${esc(name)}">`;
    else body=`<div class="optCard sel"><b>${esc(name)}</b>
      <p>Review before creating. The tunnel is brought up, enabled at boot,
      and its handshake is verified.</p>
      <div class="route"><b>SERVER</b> ${esc(DATA.system.server_ip)} <span>→</span> ${esc(field("Endpoint"))}</div></div>
      <div class="kv"><span>Address</span><b>${esc(field("Address"))}</b></div>
      <div class="kv"><span>Endpoint</span><b>${esc(field("Endpoint"))}</b></div>
      <div class="kv"><span>DNS / MTU</span><b>panel defaults (MTU 1380)</b></div>`;
    dialog("Add tunnel", stepsHtml()+body+
      `<div class="dlgErr" id="addErr" role="alert"></div><div class="dlgFoot">
      ${step>1?'<button id="addBack">Back</button>':""}
      <button class="primary" id="addNext">${step<3?"Continue":"Create tunnel"}</button></div>`);
    const errBox=$("#addErr");
    const showErr=m=>{ errBox.textContent=m; errBox.classList.add("on");
      errBox.scrollIntoView({block:"nearest"}); };
    if(step===1){
      const ta=$("#addConf");
      const up=bindUpload("addFile",
        (txt,f)=>{ conf=txt; upText=txt; upMeta={name:f.name,size:f.size};
          ta.value=txt; errBox.classList.remove("on"); },
        ()=>{ conf=""; upText=null; upMeta=null; ta.value=""; },
        upMeta);
      ta.oninput=()=>{ conf=ta.value;
        if(upMeta && ta.value!==upText){ upMeta=null; upText=null; if(up) up.reset(); } };
    }
    const back=$("#addBack"); if(back) back.onclick=()=>{ step--; draw(); };
    $("#addNext").onclick=async()=>{
      if(step===1){ conf=$("#addConf").value;
        if(placeholderConf(conf)){
          showErr("Paste your real config — placeholder detected (… values are just the example)"); return; }
        const missing=["PrivateKey","Address","PublicKey","Endpoint"]
          .filter(k=>!new RegExp("^\\s*"+k+"\\s*=\\s*\\S","mi").test(conf));
        if(missing.length){
          showErr("That does not look like a WireGuard .conf — missing: "+
            missing.join(", ")); return; }
        step=2; draw(); const i=$("#addName"); if(i) i.focus(); }
      else if(step===2){ name=$("#addName").value.trim();
        if(!/^[A-Za-z0-9_-]{1,15}$/.test(name)){
          showErr("Invalid name: letters, numbers, - and _ only, max 15 chars"); return; }
        if(DATA && DATA.tunnels.some(t=>t.name===name)){
          showErr(name+" already exists — pick another name"); return; }
        step=3; draw(); }
      else {
        if(BUSY){ showErr("Another action is still running — wait a moment, then tap Create tunnel again"); return; }
        const btn=$("#addNext"), bk=$("#addBack");
        BUSY=true; updateBusy();
        btn.disabled=true; if(bk) bk.disabled=true;
        btn.textContent="Creating… bringing tunnel up";
        errBox.classList.remove("on");
        try{
          const r=await post("tunnel/add",{name, conf});
          SECTION="tunnels";
          $("#dlg").close();
          toast("Tunnel "+name+" created"+(r.handshake?"":" — no handshake yet, check endpoint / keys"));
          await refresh();
        }catch(e){
          showErr("Could not create tunnel: "+e.message);
          btn.disabled=false; if(bk) bk.disabled=false;
          btn.textContent="Create tunnel";
        }finally{ BUSY=false; updateBusy(); }
      }
    };
  }
  draw();
}
async function watchdogDialog(){
  let w;
  try{ w = await api("watchdog"); }
  catch(e){ toast(e.message,true); return; }
  dialog("Watchdog", `<p class="muted">Status: <b class="${w.active?"up":"warn"}">${w.active?"ON":"OFF"}</b>
    ${w.installed?"":"· not installed (install it from Outbound's watchdog menu)"}</p>
    ${codeBlock(w.status||"", "margin-top:10px")}<p class="muted" style="margin:12px 0 6px">Log (last 50 lines)</p>
    ${codeBlock(w.log||"(empty)")}`);
}
/* Tunnel details modal, BackPack layout: live chart, carrying/peak/uptime,
   overview + peer rows, last-24h chart, per-day bars, link test, config
   history. Live parts refresh every 2s while open. */
async function metricsDialog(n){
  const gen=++DLG_GEN; DLG_OPENER=document.activeElement;
  const t0=(DATA && DATA.tunnels.find(x=>x.name===n)) || {name:n};
  let M=null, timer=null, link=null, metDaySel=null;
  const d=$("#dlg"); d.classList.add("wide");
  const dur=s=>{ if(s==null) return "—"; s=Math.max(0,Math.floor(s));
    if(s<60) return s+"s"; if(s<3600) return Math.floor(s/60)+"m";
    if(s<86400) return Math.floor(s/3600)+"h "+Math.floor(s%3600/60)+"m";
    return Math.floor(s/86400)+"d "+Math.floor(s%86400/3600)+"h"; };
  const pct=v=>v==null?"collecting…":v+"%";
  const mb=v=>v==null?"collecting…":(v>=100?v.toFixed(0):v.toFixed(1))+" Mb/s";
  $("#dlgBody").innerHTML = `
    <div class="dh"><span class="cc">${esc((t0.country||"??").toUpperCase())}</span>
      <span class="ttl2"><b id="dlgTitle">${esc(n)}</b>
      <small>${esc(t0.flag||"")} ${esc((t0.country||"").toUpperCase())} · ${esc(t0.endpoint||"")} · WireGuard</small></span>
      <span class="statePill" id="metState"><i></i><span>…</span></span>
      <button class="x" id="metX" aria-label="Close">
      <svg width="15" height="15" viewBox="0 0 24 24"><path d="M18 6L6 18M6 6l12 12"/></svg></button></div>
    <div class="dbody">
      <div class="metLegend"><span><i></i>Down</span><span class="upL"><i></i>Up</span></div>
      <canvas class="metChart" id="metLive" role="img" aria-label="Live traffic chart"></canvas>
      <div class="metBig"><span>Carrying now</span><span class="arr">↓</span>
        <b id="metCarry">—</b></div>
      <div class="metBig"><span>Peak in the day</span><b id="metPeak">collecting…</b></div>
      <div class="metBig"><span>Up, last 24 hours</span><b id="metUp24">collecting…</b></div>
      <div class="metSec">Overview</div>
      <div id="metOverview"><p class="muted">Loading…</p></div>
      <div class="metSec">Peer</div>
      <div id="metPeer"><p class="muted">Loading…</p></div>
      <div class="metSec">Last 24 hours</div>
      <div class="metLegend"><span><i></i>Down</span><span class="upL"><i></i>Up</span></div>
      <canvas class="metChart" id="metDay" role="img" aria-label="Last 24 hours traffic chart"></canvas>
      <div class="metAxis" id="metDayAxis"></div>
      <div class="chartNote" id="metDayNote" hidden></div>
      <div class="metSec">Per day — ↓ down · ↑ up</div>
      <div id="metWeek"><p class="muted">collecting history…</p></div>
      <div class="metSec">Uptime</div>
      <div class="kv"><span>Last 24 hours</span><b id="metUp24b">collecting…</b></div>
      <div class="kv"><span>Last 7 days</span><b id="metUp7">collecting…</b></div>
      <div class="metSec">Link test</div>
      <div class="metCard"><b>Latency, jitter and loss to ${esc(t0.endpoint||"endpoint")}</b>
        <p>20 pings through the tunnel, about 10 seconds.</p>
        <div id="metLinkRes"></div>
        <button class="primary" id="metLinkBtn">Run ~10s</button></div>
      <div class="metSec">Config history</div>
      <div id="metCfg"><p class="muted">Loading…</p></div>
      <div class="dlgFoot"><span class="cnt" style="margin-right:auto;font-size:12px;color:var(--dim)">
        Updates every few seconds while this is open.</span>
        <button id="metCopyAll">Copy all</button>
        <button id="metClose">Close</button></div>
    </div>`;
  if(!d.open) d.showModal();
  const cur=()=>(DATA && DATA.tunnels.find(x=>x.name===n)) || t0;
  function renderWeek(){
    const wk=$("#metWeek"), days=(M&&M.per_day)||[];
    if(!wk) return;
    if(!days.some(x=>x.has||x.rx||x.tx)){
      wk.innerHTML=`<p class="muted">collecting history…</p>`; return; }
    const max=Math.max(1,...days.map(x=>Math.max(x.rx,x.tx)));
    const h=v=>v?Math.max(3,Math.round(v/max*74)):0;
    const selIdx=days.findIndex(x=>x.day_start===metDaySel);
    let tip="";
    if(selIdx>=0){ const x=days[selIdx];
      tip=dayTipHtml({day_start:x.day_start, rx:x.rx, tx:x.tx,
        total:x.rx+x.tx, has:!!(x.has||x.rx||x.tx),
        today:selIdx===days.length-1}, selIdx,
        67+Math.max(h(x.rx),h(x.tx)),
        days.find(y=>y.has||y.rx||y.tx) &&
          {day_start:(days.find(y=>y.has||y.rx||y.tx)||{}).day_start,
           today:days.findIndex(y=>y.has||y.rx||y.tx)===days.length-1}); }
    wk.innerHTML=`<div class="dayBars">${tip}${days.map((x,i)=>{
      const dt=new Date(x.day_start*1000), now=new Date();
      const wd=dt.toLocaleDateString(undefined,{weekday:"short"});
      const today=dt.getFullYear()===now.getFullYear() &&
        dt.getMonth()===now.getMonth() && dt.getDate()===now.getDate();
      return `<button type="button" class="dayCol${today?" today":""}${
        x.day_start===metDaySel?" sel":""}" data-metday="${x.day_start}"
        aria-pressed="${x.day_start===metDaySel}"
        aria-label="${dayFull(x.day_start)} ↓${bytes(x.rx)} ↑${bytes(x.tx)}">
        <span class="bars"><i style="height:${h(x.rx)}px"></i>
        <i class="u" style="height:${h(x.tx)}px"></i></span>
        <small>${esc(wd)}</small>
        <span class="dv"><span>↓${bytesShort(x.rx)}</span><span>↑${bytesShort(x.tx)}</span></span></button>`;
    }).join("")}</div>`; }
  const metWeekEl=$("#metWeek");
  if(metWeekEl) metWeekEl.addEventListener("click", e=>{
    const col=e.target.closest ? e.target.closest("[data-metday]") : null;
    if(!col) return;
    const ts=Number(col.dataset.metday);
    metDaySel = metDaySel===ts ? null : ts; renderWeek(); });
  const metDocClick=e=>{
    if(metDaySel==null || !d.open) return;
    if(e.target.closest && e.target.closest("#metWeek")) return;
    metDaySel=null; renderWeek(); };
  document.addEventListener("click", metDocClick);
  function live(){
    if(!d.open || gen!==DLG_GEN){ clearInterval(timer); return; }
    if(++liveTicks%15===0) load();   // reload metrics every ~30s
    const t=cur(), p=pingOf(t);
    const st=$("#metState"), tst=stateOf(t);
    if(st){ st.className="statePill "+(tst==="online"?"on":STATE_CLS[tst]);
      st.querySelector("span").textContent=STATE_LABEL[tst]; }
    const carry=$("#metCarry");
    if(carry) carry.textContent=t.up
      ? mbps((t.rx_rate||0)+(t.tx_rate||0))+" Mb/s" : "0 Mb/s";
    spark("metLive", HIST[n]);
    const hs=$("#metHs"); if(hs) hs.textContent=age(t.handshake_age);
    const pg=$("#metPing");
    if(pg) pg.textContent=p.known?(p.ms==null?"no reply":
      (Math.round(p.ms*10)/10)+" ms · "+Math.round(p.loss||0)+"% loss"):"measuring…";
    const skv=$("#metStateKv"); if(skv) skv.textContent=STATE_LABEL[tst];
    const tin=$("#metTin"); if(tin) tin.textContent=bytes(t.rx);
    const tout=$("#metTout"); if(tout) tout.textContent=bytes(t.tx);
  }
  function drawMetrics(){
    if(!M) return;
    const t=M.tunnel||cur();
    $("#metPeak").textContent=mb(M.peak_day_mbps);
    $("#metUp24").textContent=pct(M.uptime_24h);
    $("#metUp24b").textContent=pct(M.uptime_24h);
    $("#metUp7").textContent=pct(M.uptime_7d);
    const upSecs=M.up_since?nowS()-M.up_since:null;
    $("#metOverview").innerHTML=`
      <div class="kv"><span>State</span><b id="metStateKv">${STATE_LABEL[stateOf(t)]}</b></div>
      <div class="kv"><span>Tunnel uptime</span><b>${t.up
        ? (upSecs!=null?dur(upSecs):"handshake "+age(t.handshake_age))
        : "—"}</b></div>
      <div class="kv"><span>Traffic in</span><b id="metTin">${bytes(t.rx)}</b></div>
      <div class="kv"><span>Traffic out</span><b id="metTout">${bytes(t.tx)}</b></div>
      <div class="kv"><span>Table / fwmark</span><b>${t.mark ?? "—"}</b></div>
      <div class="kv"><span>IPv6</span><b>${t.ipv6?"on":"off"}</b></div>`;
    $("#metPeer").innerHTML=`
      <div class="kv"><span>Peer endpoint</span><b>${esc(t.endpoint||"—")}</b></div>
      <div class="kv"><span>Allowed IPs</span><b>${esc(M.allowed_ips||"—")}</b></div>
      <div class="kv"><span>Persistent keepalive</span><b>${M.keepalive!=null?M.keepalive+"s":"off"}</b></div>
      <div class="kv"><span>Latest handshake</span><b id="metHs">${age(t.handshake_age)}</b></div>
      <div class="kv"><span>Ping</span><b id="metPing">measuring…</b></div>`;
    const pts=(M.last24 && M.last24.points)||[];
    spark("metDay", pts.map(p=>[p.rx_rate,p.tx_rate]));
    const ax=$("#metDayAxis");
    if(ax && M.last24){
      const f=ts=>new Date(ts*1000).toTimeString().slice(0,5);
      ax.innerHTML=`<span>${f(M.last24.from)}</span><span>${f((M.last24.from+M.last24.to)/2)}</span><span>now</span>`;
    }
    const dn=$("#metDayNote");
    if(dn){
      const txt=collectingNote(M.last24, "24h");
      dn.textContent=txt; dn.hidden=!txt;
    }
    renderWeek();
    const cfg=$("#metCfg"), hist=M.config_history||[];
    if(cfg) cfg.innerHTML = hist.length
      ? hist.map(h=>`<div class="kv"><span>${esc(new Date(h.ts*1000).toLocaleString())}</span>
          <b>${esc(h.file)} · ${bytes(h.size)}</b></div>`).join("")
      : `<p class="muted">No changes yet, so no earlier configuration is kept.</p>`;
    live();
  }
  let loadBusy=false, liveTicks=0;
  async function load(){
    if(loadBusy || !d.open || gen!==DLG_GEN) return;
    loadBusy=true;
    try{ const m=await api("tunnel/metrics?name="+encodeURIComponent(n));
      if(!d.open || gen!==DLG_GEN) return;
      M=m; drawMetrics(); }
    catch(e){ if(d.open && gen===DLG_GEN){ const o=$("#metOverview");
      if(o && !M) o.innerHTML=`<p class="muted">Could not load metrics: ${esc(e.message)}</p>`;
      else toast("Metrics refresh failed — showing last loaded data", true); } }
    finally{ loadBusy=false; }
  }
  const summaryText=()=>{
    const t=cur(), p=pingOf(t);
    const L=[`Outbound tunnel: ${n}`,
      `${(t.country||"").toUpperCase()} · ${t.endpoint||"?"} · WireGuard · ${STATE_LABEL[stateOf(t)]}`,
      `Carrying now: ${t.up?mbps((t.rx_rate||0)+(t.tx_rate||0)):"0"} Mb/s`+
        (M&&M.peak_day_mbps!=null?` · peak in the day ${mb(M.peak_day_mbps)}`:""),
      `Traffic in ${bytes(t.rx)} · out ${bytes(t.tx)} · table ${t.mark ?? "—"} · IPv6 ${t.ipv6?"on":"off"}`,
      `Handshake ${age(t.handshake_age)}`+
        (p.ms!=null?` · ping ${Math.round(p.ms)} ms · ${Math.round(p.loss||0)}% loss`:"")];
    if(!M) L.push("Metrics: not loaded yet");
    if(M){ L.push(`Metrics generated: ${new Date((M.generated_ts||0)*1000).toLocaleString()}`);
      L.push(`Uptime 24h ${pct(M.uptime_24h)} · 7d ${pct(M.uptime_7d)}`);
      L.push("Per day: "+(M.per_day||[]).map(x=>
        new Date(x.day_start*1000).toLocaleDateString(undefined,{weekday:"short"})+
        ` ↓${bytes(x.rx)} ↑${bytes(x.tx)}`).join(" · ")); }
    if(link) L.push(`Link test: avg ${link.avg_ms} ms · jitter ${link.jitter_ms} ms · `+
      `loss ${link.loss_percent}% — ${link.verdict}`);
    return L.join("\n");
  };
  $("#metCopyAll").onclick=e=>copyText(summaryText(), e.currentTarget);
  $("#metLinkBtn").onclick=async e=>{
    const btn=e.currentTarget, res=$("#metLinkRes");
    btn.disabled=true; btn.textContent="Running… ~10s";
    try{
      link=await post("tunnel/link-test",{name:n},30000);
      PINGS[n]={avg_ms:link.avg_ms, loss_percent:link.loss_percent,
                ts:nowS()};
      res.innerHTML=`
        <div class="kv"><span>Latency avg / min / max</span><b>${link.avg_ms==null?"no reply":
          link.avg_ms+" / "+link.min_ms+" / "+link.max_ms+" ms"}</b></div>
        <div class="kv"><span>Jitter</span><b>${link.jitter_ms==null?"—":link.jitter_ms+" ms"}</b></div>
        <div class="kv"><span>Loss</span><b>${link.loss_percent}% (${link.received}/${link.count} replies)</b></div>
        <p style="margin-top:10px">${esc(link.verdict)}</p>`;
    }catch(err){ res.innerHTML=`<p class="down" style="margin-top:10px">${esc(err.message)}</p>`; }
    btn.disabled=false; btn.textContent="Run again ~10s";
    live();
  };
  const close=()=>{ clearInterval(timer); d.close(); };
  $("#metX").onclick=close; $("#metClose").onclick=close;
  d.addEventListener("close", ()=>{ clearInterval(timer);
    document.removeEventListener("click", metDocClick); }, {once:true});
  live();
  await load();
  if(!d.open || gen!==DLG_GEN) return;   // closed before load finished
  timer=setInterval(()=>{ if(!document.hidden) live(); }, 2000);
}
function replaceDialog(n){
  const t=DATA.tunnels.find(x=>x.name===n); if(!t) return;
  let conf="", upMeta=null, upText=null;
  const field=k=>{ const m=conf.match(new RegExp("^\\s*"+k+"\\s*=\\s*(.+)$","mi"));
    return m?m[1].trim():""; };
  function draw(review){
    dialog("Replace "+n, `
      <p class="muted">Paste or upload the new WireGuard .conf. The tunnel keeps
      its name <b>${esc(n)}</b> and table ${t.mark ?? "-"}; the fail-closed rules are
      re-applied, the old config is backed up (.bak), and the tunnel restarts
      if it is up. If the new config fails to come up, the old one is restored.</p>
      <div class="route" style="margin-top:14px"><b>Now</b> ${esc(t.endpoint||"—")}
        <span>→</span> <b>New</b> <span id="repNewEp">${esc(field("Endpoint")||"endpoint from config")}</span></div>
      <label for="repConf">New .conf contents</label>
      <textarea id="repConf" placeholder="[Interface]&#10;PrivateKey = ...&#10;Address = ...&#10;&#10;[Peer]&#10;PublicKey = ...&#10;Endpoint = host:port">${esc(conf)}</textarea>
      <label for="repFile">…or upload a .conf file</label>
      ${uploadHtml("repFile")}
      ${review?`<div class="optCard sel" style="margin-top:14px"><b>Review</b>
        <p>${esc(t.endpoint||"—")} → ${esc(field("Endpoint"))}</p>
        <div class="kv"><span>Address</span><b>${esc(field("Address"))}</b></div>
        <div class="kv"><span>Endpoint</span><b>${esc(field("Endpoint"))}</b></div></div>`:""}
      <div class="dlgFoot"><button id="repCancel">Cancel</button>
      <button class="primary" id="repGo">${review?"Replace tunnel":"Review replace"}</button></div>`);
    const ta=$("#repConf");
    const up=bindUpload("repFile",
      (txt,f)=>{ conf=txt; upText=txt; upMeta={name:f.name,size:f.size}; draw(false); },
      ()=>{ conf=""; upText=null; upMeta=null;
        if(review){ draw(false); return; }
        ta.value="";
        const el=$("#repNewEp"); if(el) el.textContent="endpoint from config"; },
      upMeta);
    ta.oninput=()=>{ conf=ta.value;
      if(upMeta && ta.value!==upText){ upMeta=null; upText=null; if(up) up.reset(); }
      const el=$("#repNewEp"); if(el) el.textContent=field("Endpoint")||"endpoint from config";
      if(review){ review=false;
        const card=document.querySelector("#dlgBody .optCard.sel");
        if(card && card.querySelector("b") && card.querySelector("b").textContent==="Review") card.remove();
        const go=$("#repGo"); if(go) go.textContent="Review replace"; } };
    $("#repCancel").onclick=()=>document.getElementById("dlg").close();
    $("#repGo").onclick=()=>{
      conf=ta.value;
      if(placeholderConf(conf)){
        toast("Paste your real config — placeholder detected (… values are just the example)",true); return; }
      if(!/PrivateKey\s*=/.test(conf)||!/PublicKey\s*=/.test(conf)||!/Endpoint\s*=/.test(conf)||!/Address\s*=/.test(conf)){
        toast("That does not look like a WireGuard .conf (need PrivateKey, Address, PublicKey and Endpoint)",true); return; }
      if(!review){ draw(true); return; }
      act(async()=>{ const r=await post("tunnel/replace",{name:n, conf});
        document.getElementById("dlg").close(); return r; }); };
  }
  draw(false);
}
function bindCwOpts(root){
  root.querySelectorAll("[data-cw-opt]").forEach(b => b.onclick = e => {
    e.stopPropagation();
    if(b.disabled) return;
    const n=b.dataset.n, w=b.dataset.cwOpt, cw=cwOf(n);
    const t=DATA && DATA.tunnels.find(x=>x.name===n);
    if(t && !cwEnabled(w,t)) return;
    cw.win=w; cw.data=null; cw.fetched=0; cw.seq=(cw.seq||0)+1;
    closePortalMenu();
    const card=document.querySelector(`[data-tunnel="${CSS.escape(n)}"]`);
    if(card){ setText(card.querySelector("[data-cw-label]"), cwLabel(w));
      const meta=card.querySelector('[data-field="meta"]');
      if(meta && t) setText(meta, w==="live" ? metaFor(t)
        : (chartCaption(t) || "collecting history…")); }
    document.querySelectorAll(`[data-cw-menu="${CSS.escape(n)}"] [data-cw-opt]`)
      .forEach(o=>{ o.classList.toggle("on", o.dataset.cwOpt===w);
        o.setAttribute("aria-checked", o.dataset.cwOpt===w); });
    if(w==="live"){ if(t) drawCardChart(t); }
    else fetchChartHistory(n);
  });
}
function bindTunnelButtons(){
  document.querySelectorAll("[data-cw]").forEach(b => b.onclick = e => {
    e.stopPropagation();
    const m=document.querySelector(`[data-cw-menu="${CSS.escape(b.dataset.cw)}"]`);
    if(m) togglePortalMenu(m,b); });
  bindCwOpts(document);
  document.querySelectorAll("[data-menu]").forEach(b => b.onclick = e => {
    e.stopPropagation();
    const m=document.querySelector(`[data-menu-for="${CSS.escape(b.dataset.menu)}"]`);
    if(m) togglePortalMenu(m,b); });
  document.querySelectorAll("[data-a]").forEach(b => b.onclick = () => {
    closePortalMenu();
    const n=b.dataset.n, a=b.dataset.a;
    if(a==="start") act(()=>post("tunnel/start",{name:n}));
    else if(a==="stop") act(()=>post("tunnel/stop",{name:n}));
    else if(a==="restart") act(()=>post("tunnel/restart",{name:n}));
    else if(a==="ping") act(async()=>{ const p=await post("tunnel/ping",{name:n});
      p.ts=nowS(); PINGS[n]=p; return {message: n+": "+(p.avg_ms==null?"no reply":p.avg_ms+" ms")}; });
    else if(a==="metrics") metricsDialog(n);
    else if(a==="replace") replaceDialog(n);
    else if(a==="logs") logsDialog(n);
    else if(a==="outbound") api("outbounds").then(r=>{
      const o=r.outbounds.find(x=>x.tag===n);
      dialog("Xray outbound "+n, codeBlock(JSON.stringify(o,null,2)));
    }).catch(e=>toast(e.message,true));
    else if(a==="rename"){ dialog("Rename "+n, `
      <label for="renName" style="margin-top:0">New name</label><input id="renName" maxlength="15" value="${esc(n)}">
      <p class="muted" style="margin-top:10px">The tunnel restarts under the new name; update its outbound
      tag in your Xray panel afterwards.</p>
      <div class="row"><button class="primary" id="renGo">Rename</button></div>`);
      const renInput=$("#renName"); renInput.focus(); renInput.select();
      $("#renGo").onclick=()=>act(async()=>{
        const nn=$("#renName").value.trim();
        const r=await post("tunnel/rename",{name:n, new_name:nn});
        [HIST,PINGS,CHART_WIN].forEach(obj=>{
          if(obj[n]!==undefined){ obj[nn]=obj[n]; delete obj[n]; } });
        document.getElementById("dlg").close(); return r; }); }
    else if(a==="remove"){ dialog("Delete "+n, `
      <p class="down">Delete tunnel <b>${esc(n)}</b> and its config? This cannot be undone.</p>
      <div class="row"><button class="danger" id="rmGo">Yes, delete ${esc(n)}</button></div>`);
      $("#rmGo").onclick=()=>act(async()=>{ const r=await post("tunnel/remove",
        {name:n, confirm:true});
        delete HIST[n]; delete PINGS[n]; delete CHART_WIN[n];
        document.getElementById("dlg").close(); return r; }); }
  });
}
async function refresh(){
  if(!AUTHED || REFRESHING || POLLING_PAUSED || document.hidden) return;
  REFRESHING=true;
  try{
    const fresh = await api("status");
    if(!AUTHED) return;
    if(fresh.server_now) SERVER_OFFSET=fresh.server_now-Math.floor(Date.now()/1000);
    DATA = fresh;
    const liveNames=new Set(DATA.tunnels.map(x=>x.name));
    [HIST,PINGS,CHART_WIN].forEach(obj=>{
      Object.keys(obj).forEach(k=>{ if(!liveNames.has(k)) delete obj[k]; }); });
    const s=DATA.system;
    [["cpu",s.cpu],["ram",s.ram.percent],["disk",s.disk.percent],
     ["swap",s.ram.swap_percent||0],
     ["rx",Number(mbps(s.rx_rate))],
     ["tx",Number(mbps(s.tx_rate))]].forEach(([k,v])=>{
      SYS_HIST[k].push(v); if(SYS_HIST[k].length>40) SYS_HIST[k].shift(); });
    DATA.tunnels.forEach(t=>{ (HIST[t.name]=HIST[t.name]||[]).push([t.rx_rate,t.tx_rate]);
      if(HIST[t.name].length>40) HIST[t.name].shift(); });
    const sig = DATA.tunnels.map(x=>x.name).join("|");
    if(RENDERED_SECTION!==SECTION || TUNNEL_SIG!==sig){
      render();                       // first load / section / tunnel set changed
    } else {
      try{ updateInPlace(); }         // normal poll: no DOM replacement
      catch(e){ render(); }           // one fallback render, never a loop
    }
  } finally{ REFRESHING=false; }
}
function start(){
  POLLING_PAUSED=false;
  AUTHED=true; LOGIN_SHOWN=false;
  document.body.classList.remove("logged-out");
  $("#stickH").hidden = false;
  $("#logoutBtn").hidden = false;
  $("#logoutBtn").onclick = async()=>{
    stopAllPolling();                 // stop polls before the request
    try{ await post("logout"); }catch(e){}
    showLogin(); };                   // clean transition, no reload
  render();
  refresh().catch(()=>{});
  if(STATUS_TIMER) clearInterval(STATUS_TIMER);
  STATUS_TIMER=setInterval(()=>{
    if(AUTHED && CSRF && !BUSY && !POLLING_PAUSED && !document.hidden)
      refresh().catch(()=>{}); }, 2000);
}
(async()=>{ try{ const me=await api("me"); CSRF=me.csrf; start(); }
  catch(e){ showLogin(); } })();
</script></body></html>
"""


# ------------------------------------------------------------- HTTP layer ---
_sessions = {}          # token -> {"exp": ts, "csrf": str, "epoch": int}
_sessions_lock = threading.RLock()
_login_fails = {}       # ip -> [timestamps]
_login_pending = {}     # ip -> in-flight reserved attempts
_login_global = []      # failure timestamps, all IPs
_login_lock = threading.RLock()
_last_auth_reap = [0.0]
LOGIN_MAX_FAILS = 5
LOGIN_WINDOW = 300
LOGIN_GLOBAL_MAX = 60   # global failure budget per window


def _reap_auth_state():
    """Drop expired sessions/stale login fails (throttled)."""
    now = time.time()
    if now - _last_auth_reap[0] < 60:
        return
    _last_auth_reap[0] = now
    cfg, _ = load_config()
    epoch = _epoch(cfg)
    dead = []
    with _sessions_lock:
        for token, sess in list(_sessions.items()):
            if sess.get("exp", 0) <= now or sess.get("epoch", 1) != epoch:
                dead.append(token)
                _sessions.pop(token, None)
    for token in dead:
        close_terminal(token)
    with _login_lock:
        for ip in list(_login_fails):
            fails = [t for t in _login_fails[ip]
                     if now - t < LOGIN_WINDOW]
            if fails:
                _login_fails[ip] = fails
            else:
                _login_fails.pop(ip, None)
        _login_global[:] = [t for t in _login_global
                            if now - t < LOGIN_WINDOW]


def login_reserve(ip):
    """Atomically reserve one login attempt. Returns (ok, delay_s).
    Per-IP limit + global failure budget + progressive backoff delay
    based on recent failures (per-IP and global)."""
    _reap_auth_state()
    now = time.time()
    with _login_lock:
        fails = [t for t in _login_fails.get(ip, [])
                 if now - t < LOGIN_WINDOW]
        _login_fails[ip] = fails
        _login_global[:] = [t for t in _login_global
                            if now - t < LOGIN_WINDOW]
        pending = _login_pending.get(ip, 0)
        global_pending = sum(_login_pending.values())
        if len(fails) + pending >= LOGIN_MAX_FAILS:
            return False, 0.0
        if len(_login_global) + global_pending >= LOGIN_GLOBAL_MAX:
            return False, 0.0
        if len(_login_fails) > 10000 and ip not in _login_fails:
            return False, 0.0
        _login_pending[ip] = pending + 1
        delay = min(2.0, 0.15 * (2 ** min(len(fails), 4))
                    + 0.02 * min(len(_login_global), 50))
        return True, delay


def login_failed(ip):
    now = time.time()
    with _login_lock:
        _login_pending[ip] = max(0, _login_pending.get(ip, 1) - 1)
        if not _login_pending[ip]:
            _login_pending.pop(ip, None)
        fails = [t for t in _login_fails.get(ip, [])
                 if now - t < LOGIN_WINDOW]
        fails.append(now)
        _login_fails[ip] = fails
        _login_global.append(now)


def login_succeeded(ip):
    with _login_lock:
        _login_pending[ip] = max(0, _login_pending.get(ip, 1) - 1)
        if not _login_pending[ip]:
            _login_pending.pop(ip, None)
        _login_fails.pop(ip, None)


def new_session():
    """Create session atomically w.r.t. code reset (cfg lock)."""
    _reap_auth_state()
    with _cfg_lock:
        cfg, _ = load_config()
        token = secrets.token_urlsafe(32)
        csrf = secrets.token_urlsafe(24)
        with _sessions_lock:
            _sessions[token] = {"exp": time.time() + SESSION_TTL,
                                "csrf": csrf, "epoch": _epoch(cfg)}
        return token, csrf


def get_session(token):
    if not token:
        return None
    _reap_auth_state()
    cfg, _ = load_config()
    with _sessions_lock:
        sess = _sessions.get(token)
        if (sess and sess["exp"] > time.time() and
                sess.get("epoch", 1) == _epoch(cfg)):
            return sess
        expired = _sessions.pop(token, None)
    if expired:
        close_terminal(token)
    return None


def _cookie_path():
    """Scope the session cookie to the secret path (BASE in the page is
    /<secret_path>/, so API calls under it still send the cookie).
    Falls back to / if an external config has an unusual path."""
    cfg, _ = load_config()
    sp = (cfg or {}).get("secret_path") or ""
    if re.fullmatch(r"[A-Za-z0-9_-]{1,64}", sp):
        return "/%s/" % sp
    return "/"


_status_cache = {"ts": 0.0, "data": None}
_status_lock = threading.Lock()


def status_payload():
    """Coalesced status: concurrent polls share one computation;
    cached 0.8s. panel_access reflects listener vs config honestly."""
    now = time.time()
    if _status_cache["data"] is not None and now - _status_cache["ts"] < 0.8:
        return _status_cache["data"]
    with _status_lock:
        now = time.time()
        if (_status_cache["data"] is not None
                and now - _status_cache["ts"] < 0.8):
            return _status_cache["data"]
        cfg, _ = load_config()
        wd = watchdog_info()
        configured_port = cfg.get("port", 7788)
        listening_port = _listener.get("port")
        tls_configured = bool(cfg.get("tls_enabled"))
        tls_listening = bool(_listener.get("tls"))
        data = {
            "server_now": int(time.time()),
            "system": system_info(),
            "overview": overview_daily(),
            "history": history_span(),
            "tunnels": [tunnel_info(n) for n in conf_names()],
            "watchdog_active": wd["active"],
            "panel_access": {
                "port": configured_port,
                "configured_port": configured_port,
                "listening_port": listening_port,
                "secret_path": cfg["secret_path"],
                "tls_enabled": tls_listening,
                "tls_configured": tls_configured,
                "restart_required": bool(
                    listening_port is not None
                    and (listening_port != configured_port
                         or tls_listening != tls_configured)),
            },
        }
        _status_cache.update(ts=time.time(), data=data)
        return data


def _tunnel_exists(name):
    return name in conf_names()


class Handler(BaseHTTPRequestHandler):
    server_version = "panel"
    sys_version = ""
    protocol_version = "HTTP/1.1"
    timeout = 15          # handler/socket timeout (slow-loris bound)

    def version_string(self):
        return "panel"

    def log_message(self, fmt, *args):   # keep the journal quiet
        pass

    # -- helpers ---------------------------------------------------------
    def _send(self, code, body, ctype="application/json", extra=None):
        if isinstance(body, (dict, list)):
            body = json.dumps(body).encode()
        elif isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Security-Policy",
                         "default-src 'self'; script-src 'self' "
                         "'unsafe-inline'; style-src 'self' 'unsafe-inline'; "
                         "img-src 'self' data:; connect-src 'self'; "
                         "frame-ancestors 'none'; base-uri 'none'; "
                         "form-action 'self'")
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("Permissions-Policy",
                         "camera=(), microphone=(), geolocation=()")
        if isinstance(self.connection, ssl.SSLSocket):
            self.send_header("Strict-Transport-Security",
                             "max-age=31536000")
        if isinstance(extra, dict):
            extra = list(extra.items())
        for k, v in (extra or []):
            self.send_header(k, v)
        if self.close_connection:
            self.send_header("Connection", "close")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def _json_body(self):
        """Parsed JSON object body, or None after sending a 400/413.
        Non-object JSON, wrong content-length and oversized bodies are
        client errors, never 500s; oversized/unread bodies close the
        connection so leftover bytes can't poison keep-alive parsing."""
        if self.headers.get("Transfer-Encoding"):
            self.close_connection = True
            self._send(400, {"error": "unsupported transfer encoding"})
            return None
        raw_len = self.headers.get("Content-Length")
        try:
            n = int(raw_len) if raw_len is not None else 0
        except ValueError:
            self.close_connection = True
            self._send(400, {"error": "bad Content-Length"})
            return None
        if n < 0:
            self.close_connection = True
            self._send(400, {"error": "bad Content-Length"})
            return None
        if n > 1_000_000:
            self.close_connection = True
            self._send(413, {"error": "request body too large"})
            return None
        if n == 0:
            return {}
        try:
            body = json.loads(self.rfile.read(n))
        except ValueError:
            self._send(400, {"error": "invalid JSON body"})
            return None
        if not isinstance(body, dict):
            self._send(400, {"error": "JSON body must be an object"})
            return None
        # Wrong field types are 400s, not 500s downstream.
        for key in ("code", "data", "conf", "new_name", "name",
                    "secret_path"):
            if key in body and not isinstance(body[key], str):
                self._send(400, {"error": "%s must be a string" % key})
                return None
        for key in ("new", "enable", "confirm"):
            if key in body and not isinstance(body[key], bool):
                self._send(400, {"error": "%s must be a boolean" % key})
                return None
        for key in ("cols", "rows", "port"):
            if key in body and (isinstance(body[key], bool)
                                or not isinstance(body[key], int)):
                self._send(400, {"error": "%s must be an integer" % key})
                return None
        return body

    def _cookie(self, name):
        for part in (self.headers.get("Cookie") or "").split(";"):
            k, _, v = part.strip().partition("=")
            if k == name:
                return v
        return None

    def _route(self):
        """(rest_path, query) when the URL is under the secret path, else None."""
        cfg, _ = load_config()
        parsed = urlparse(self.path)
        prefix = "/" + cfg["secret_path"]
        if parsed.path == prefix:
            return "/", parse_qs(parsed.query)
        if parsed.path.startswith(prefix + "/"):
            return parsed.path[len(prefix):], parse_qs(parsed.query)
        return None

    def _auth(self, need_csrf=False):
        sess = get_session(self._cookie("wgm_session"))
        if not sess:
            self._send(401, {"error": "login required"})
            return None
        if need_csrf and not hmac.compare_digest(
                (self.headers.get("X-CSRF") or "").encode(),
                str(sess["csrf"]).encode()):
            self._send(403, {"error": "bad CSRF token"})
            return None
        return sess

    @staticmethod
    def _valid_name(body):
        name = (body or {}).get("name", "")
        if not isinstance(name, str):
            return None
        return name if NAME_RE.match(name) and name not in RESERVED else None

    # -- GET -------------------------------------------------------------
    def do_GET(self):
        route = self._route()
        if route is None:
            return self._send(404, {"error": "not found"})
        path, query = route
        if path in ("/", ""):
            return self._send(200, PAGE, "text/html; charset=utf-8")
        if not path.startswith("/api/"):
            return self._send(404, {"error": "not found"})
        sess = self._auth()
        if not sess:
            return
        api = path[5:]
        try:
            if api == "me":
                return self._send(200, {"ok": True, "csrf": sess["csrf"]})
            if api == "status":
                return self._send(200, status_payload())
            if api == "terminal/output":
                term = get_terminal(self._cookie("wgm_session"))
                if term is None:
                    return self._send(200, {"output": "", "offset": 0,
                                            "alive": False, "reset": True})
                try:
                    since = int((query.get("since") or ["0"])[0])
                except ValueError:
                    since = 0
                return self._send(200, term.read_since(since))
            if api == "tunnel/history":
                name = (query.get("name") or [""])[0]
                window = (query.get("window") or ["live"])[0]
                if not NAME_RE.match(name or "") or name in RESERVED:
                    return self._send(400, {"error": "bad tunnel name"})
                if not _tunnel_exists(name):
                    return self._send(404, {"error": "not found"})
                if window not in HISTORY_WINDOWS:
                    return self._send(400, {"error": "bad chart window"})
                return self._send(200, tunnel_history(name, window))
            if api == "tunnel/metrics":
                name = (query.get("name") or [""])[0]
                if not NAME_RE.match(name or "") or name in RESERVED:
                    return self._send(400, {"error": "bad tunnel name"})
                if not _tunnel_exists(name):
                    return self._send(404, {"error": "not found"})
                return self._send(200, tunnel_metrics(name))
            if api == "outbounds":
                return self._send(200, {"outbounds":
                                        [xray_outbound(n) for n in conf_names()]})
            if api == "watchdog":
                return self._send(200, watchdog_info())
            if api == "logs":
                name = (query.get("name") or [""])[0]
                if not NAME_RE.match(name or "") or name in RESERVED:
                    return self._send(400, {"error": "bad tunnel name"})
                if not _tunnel_exists(name):
                    return self._send(404, {"error": "not found"})
                raw_since = (query.get("since") or [None])[0]
                if raw_since is None:
                    since = None
                else:
                    try:
                        since = float(raw_since)
                    except (TypeError, ValueError):
                        return self._send(400, {"error": "bad since"})
                    if (not math.isfinite(since) or since < 0
                            or since > time.time() + 86400):
                        return self._send(400, {"error": "bad since"})
                return self._send(200, tunnel_logs_payload(name, since))
            if api == "backup":
                return self._send(405, {"error": "method not allowed"},
                                  extra={"Allow": "POST"})
        except Exception as e:
            print("wgm-panel: GET error %s" % type(e).__name__, flush=True)
            return self._send(500, {"error": "internal error"})
        return self._send(404, {"error": "not found"})

    def do_HEAD(self):
        route = self._route()
        if route is None:
            return self._send(404, {"error": "not found"})
        path, _query = route
        if path in ("/", ""):
            return self._send(200, PAGE, "text/html; charset=utf-8")
        # In particular HEAD /api/backup must not build the tarball.
        return self._send(405, {"error": "method not allowed"},
                          extra={"Allow": "GET, POST"})

    # -- POST ------------------------------------------------------------
    def do_POST(self):
        route = self._route()
        if route is None:
            return self._send(404, {"error": "not found"})
        path, _query = route
        if not path.startswith("/api/"):
            return self._send(404, {"error": "not found"})
        api = path[5:]
        body = self._json_body()
        if body is None:
            return
        if api == "login":
            ip = self.client_address[0]
            reserved, delay = login_reserve(ip)
            if not reserved:
                _audit("login-rate-limited", ip)
                return self._send(429, {"error":
                    "too many failed attempts — wait a few minutes"})
            if delay:
                time.sleep(delay)                   # progressive backoff
            if not check_code(body.get("code", "")):
                login_failed(ip)
                _audit("login-failed", ip)
                return self._send(401, {"error": "wrong login code"})
            login_succeeded(ip)
            _audit("login-ok", ip)
            token, csrf = new_session()
            secure = "; Secure" if isinstance(self.connection, ssl.SSLSocket) else ""
            return self._send(200, {"ok": True, "csrf": csrf}, extra=[
                ("Set-Cookie", "wgm_session=%s; Path=%s; HttpOnly; "
                               "SameSite=Strict; Max-Age=%d%s"
                               % (token, _cookie_path(), SESSION_TTL,
                                  secure)),
                # clear any legacy Path=/ cookie from older panels
                ("Set-Cookie", "wgm_session=; Path=/; HttpOnly; "
                               "SameSite=Strict; Max-Age=0")])
        sess = self._auth(need_csrf=True)
        if not sess:
            return
        ip = self.client_address[0]
        try:
            if api == "backup":
                data = backup_targz()
                _audit("backup-downloaded", ip)
                stamp = time.strftime("%Y%m%d-%H%M%S")
                return self._send(200, data, "application/gzip", {
                    "Content-Disposition":
                        'attachment; filename="wg-backup-%s.tar.gz"' % stamp})
            if api == "terminal/open":
                term = open_terminal(self._cookie("wgm_session"),
                                     self.client_address[0],
                                     force_new=bool(body.get("new")))
                cols, rows = term.resize(body.get("cols"), body.get("rows"))
                return self._send(200, {"ok": True, "alive": term.alive,
                                        "cols": cols, "rows": rows})
            if api == "terminal/input":
                term = get_terminal(self._cookie("wgm_session"))
                if term is None:
                    return self._send(400, {"error": "shell is not open"})
                term.write(body.get("data", ""))
                return self._send(200, {"ok": True, "alive": term.alive})
            if api == "terminal/resize":
                term = get_terminal(self._cookie("wgm_session"))
                if term is None:
                    return self._send(400, {"error": "shell is not open"})
                cols, rows = term.resize(body.get("cols"), body.get("rows"))
                return self._send(200, {"ok": True, "cols": cols, "rows": rows})
            if api == "logout":
                _audit("logout", ip)
                close_terminal(self._cookie("wgm_session"))
                with _sessions_lock:
                    _sessions.pop(self._cookie("wgm_session"), None)
                return self._send(200, {"ok": True}, extra=[
                    ("Set-Cookie", "wgm_session=; Path=%s; HttpOnly; "
                                   "SameSite=Strict; Max-Age=0"
                                   % _cookie_path()),
                    ("Set-Cookie", "wgm_session=; Path=/; HttpOnly; "
                                   "SameSite=Strict; Max-Age=0")])
            if api == "tunnel/ping-all":
                from concurrent.futures import ThreadPoolExecutor
                names = conf_names()
                with ThreadPoolExecutor(max_workers=4) as ex:
                    results = list(ex.map(ping_tunnel, names))
                return self._send(200, {"results": results})
            if api == "tunnel/restart-all":
                _audit("tunnel-restart-all", ip)
                results = restart_all()
                done = sum(1 for r in results
                           if r["ok"] and r["message"] == "restarted")
                return self._send(200, {"results": results, "message":
                    "Restarted %d tunnel(s)" % done})
            if api == "check-all":
                return self._send(200, {"results": [
                    {"name": n, "checks": check_tunnel(n)} for n in conf_names()]})
            if api == "watchdog/toggle":
                enable = bool(body.get("enable"))
                with _mutation_lock:
                    rc, out = sys_mutate(["systemctl",
                                          "enable" if enable else "disable",
                                          "--now", "wg-watchdog.timer"])
                _watchdog_cache.update(ts=0, data=None)
                if rc != 0:
                    return self._send(400, {"error":
                        "could not %s watchdog timer"
                        % ("enable" if enable else "disable")})
                _audit("watchdog-" + ("enabled" if enable else "disabled"), ip)
                return self._send(200, {"message":
                    "Watchdog timer %s" % ("enabled" if enable else "disabled")})
            if api == "panel-access":
                kw = {}
                if "port" in body:
                    port = body["port"]
                    if (isinstance(port, bool)
                            or not isinstance(port, int)
                            or not 1 <= port <= 65535):
                        return self._send(400, {"error": "bad port"})
                    kw["port"] = port
                if "secret_path" in body:
                    sp = body["secret_path"]
                    if not re.fullmatch(r"[A-Za-z0-9_-]{8,64}", sp):
                        return self._send(400, {"error":
                            "secret path: 8-64 letters/numbers/-/_"})
                    kw["secret_path"] = sp
                cfg_before, _ = load_config()
                path_changed = ("secret_path" in kw and kw["secret_path"]
                                != cfg_before.get("secret_path"))
                port_changed = ("port" in kw
                                and kw["port"] != cfg_before.get("port"))
                if path_changed:
                    kw["auth_epoch"] = _bump_epoch(cfg_before)
                if kw:
                    update_config(**kw)
                if path_changed:
                    _audit("panel-path-changed", ip)
                    close_all_terminals()
                if port_changed:
                    _audit("panel-port-changed", ip)
                cfg_after, _ = load_config()
                listening = _listener.get("port") or cfg_after.get("port")
                new_url = panel_url(listening)
                configured_url = panel_url(cfg_after.get("port"))
                if path_changed and port_changed:
                    msg = ("Secret path changed (all sessions signed out). "
                           "New URL now: %s — port %s applies after "
                           "restarting the panel, then use %s"
                           % (new_url, cfg_after.get("port"), configured_url))
                elif path_changed:
                    msg = ("Secret path changed (all sessions signed out). "
                           "New URL: %s" % new_url)
                elif port_changed:
                    msg = ("Port saved. Restart the panel to apply: "
                           "systemctl restart wgm-panel — then use %s"
                           % configured_url)
                else:
                    msg = "No changes."
                return self._send(200, {
                    "message": msg, "new_url": new_url,
                    "configured_url": configured_url,
                    "path_changed": path_changed,
                    "port_changed": port_changed,
                    "restart_required": port_changed,
                    "secret_path": cfg_after["secret_path"]})
            if api == "panel-access/reset-code":
                return self._send(200, {"code": reset_code(ip),
                                        "message": "New login code generated"})
            if api == "tunnel/add":
                name = self._valid_name(body)
                if not name:
                    return self._send(400, {"error":
                        "Invalid name: letters, numbers, - and _ only, max 15 chars"})
                result = add_tunnel(name, body.get("conf", ""))
                _audit("tunnel-added:" + name, ip)
                return self._send(200, result)
            if api not in ("tunnel/start", "tunnel/stop", "tunnel/restart",
                           "tunnel/replace", "tunnel/rename", "tunnel/remove",
                           "tunnel/check", "tunnel/ping", "tunnel/link-test"):
                return self._send(404, {"error": "not found"})
            # everything below acts on one existing tunnel
            name = self._valid_name(body)
            if not name:
                return self._send(400, {"error": "bad tunnel name"})
            if not _tunnel_exists(name):
                return self._send(404, {"error": "not found"})
            if api in ("tunnel/start", "tunnel/stop", "tunnel/restart"):
                fn = {"tunnel/start": start_tunnel,
                      "tunnel/stop": stop_tunnel,
                      "tunnel/restart": restart_tunnel}[api]
                ok, msg = fn(name)
                if ok:
                    _audit(api.replace("/", "-") + ":" + name, ip)
                return self._send(200 if ok else 400,
                                  {"message": msg} if ok else {"error": msg})
            if api == "tunnel/replace":
                result = replace_tunnel(name, body.get("conf", ""))
                _audit("tunnel-replaced:" + name, ip)
                return self._send(200, result)
            if api == "tunnel/rename":
                msg = rename_tunnel(name, body.get("new_name", ""))
                _audit("tunnel-renamed:" + name, ip)
                return self._send(200, {"message": msg})
            if api == "tunnel/remove":
                if body.get("confirm") is not True:
                    return self._send(400, {"error": "confirm required"})
                msg = remove_tunnel(name)
                _audit("tunnel-removed:" + name, ip)
                return self._send(200, {"message": msg})
            if api == "tunnel/check":
                return self._send(200, {"checks": check_tunnel(name)})
            if api == "tunnel/ping":
                return self._send(200, ping_tunnel(name))
            if api == "tunnel/link-test":
                return self._send(200, link_test(name))
        except ValueError as e:
            return self._send(400, {"error": str(e)})
        except Exception as e:
            print("wgm-panel: POST error %s" % type(e).__name__, flush=True)
            return self._send(500, {"error": "internal error"})
        return self._send(404, {"error": "not found"})


# ------------------------------------------------------------------- main ---
def print_access(port, fresh_code=None, show_code=True):
    """Explicit CLI display (--show/reset/first create). Serve mode does
    NOT call this except on first creation, so code/path never land in
    the journal on every restart."""
    cfg, _ = load_config()
    print("Outbound Panel v%s" % VERSION)
    print("  URL:        %s" % panel_url(port))
    if show_code:
        code = fresh_code or cfg.get("code_plain")
        print("  Login code: %s" % (code or "(reset to show a new one)"))
    print("  Certificate: %s" % ("self-signed HTTPS"
                                 if cfg.get("tls_enabled")
                                 else "plain HTTP"))


class PanelHTTPServer(ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 128
    allow_reuse_address = True
    _conn_sem = threading.BoundedSemaphore(64)

    def process_request(self, request, client_address):
        if not self._conn_sem.acquire(blocking=False):
            try:
                request.close()
            except OSError:
                pass
            return
        try:
            super().process_request(request, client_address)
        except Exception:
            self._conn_sem.release()
            raise

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self._conn_sem.release()


def _valid_port(value):
    return isinstance(value, int) and not isinstance(value, bool) \
        and 1 <= value <= 65535


def main(argv=None):
    ap = argparse.ArgumentParser(description="Outbound web panel (BackPack-style)")
    ap.add_argument("--port", type=int, default=None)
    ap.add_argument("--bind", default=os.environ.get("WGM_BIND", "0.0.0.0"))
    ap.add_argument("--tls-cert", default=os.environ.get("WGM_TLS_CERT"))
    ap.add_argument("--tls-key", default=os.environ.get("WGM_TLS_KEY"))
    ap.add_argument("--show", action="store_true",
                    help="print panel URL and login code")
    ap.add_argument("--reset-code", action="store_true",
                    help="generate and print a new login code")
    ap.add_argument("--info-json", action="store_true",
                    help="print URL/path/code as JSON (CLI use only)")
    ap.add_argument("--set-port", type=int)
    ap.add_argument("--set-path")
    ap.add_argument("--enable-tls", action="store_true")
    ap.add_argument("--disable-tls", action="store_true")
    args = ap.parse_args(argv)

    cfg, fresh = load_config()
    try:
        port = args.port if args.port is not None else int(
            os.environ.get("WGM_PORT", cfg.get("port", 7788)))
    except ValueError:
        print("bad port"); return 2
    if not _valid_port(port):
        print("bad port"); return 2
    # Validate bind address (IP or resolvable hostname).
    try:
        ipaddress.ip_address(args.bind)
    except ValueError:
        if not re.fullmatch(r"[A-Za-z0-9._-]+", args.bind or ""):
            print("bad bind address"); return 2
        try:
            socket.gethostbyname(args.bind)
        except OSError:
            print("bad bind address"); return 2
    if args.port:
        update_config(port=args.port)
        cfg, _ = load_config()
    if args.reset_code:
        code = reset_code()
        print_access(port, code)
        return 0
    if args.info_json:
        cfg, _ = load_config()
        print(json.dumps({
            "url": panel_url(port), "port": port,
            "secret_path": cfg["secret_path"],
            "code": cfg.get("code_plain"),
            "tls_enabled": bool(cfg.get("tls_enabled"))}))
        return 0
    if args.set_port is not None:
        if not _valid_port(args.set_port):
            print("bad port"); return 2
        update_config(port=args.set_port); _audit("port-changed")
        print_access(args.set_port, None, show_code=False); return 0
    if args.set_path:
        if not re.fullmatch(r"[A-Za-z0-9_-]{8,64}", args.set_path):
            print("secret path: 8-64 letters/numbers/-/_"); return 2
        cfg_before, _ = load_config()
        kw = {"secret_path": args.set_path}
        if args.set_path != cfg_before.get("secret_path"):
            kw["auth_epoch"] = _bump_epoch(cfg_before)
        update_config(**kw); _audit("path-changed")
        print_access(port, None, show_code=False); return 0
    if args.enable_tls:
        try:
            enable_tls()
        except ValueError as e:
            print(e); return 2
        print("Self-signed HTTPS enabled (browser will warn).")
        print_access(port, None, show_code=False); return 0
    if args.disable_tls:
        disable_tls(); print("Certificate disabled; plain HTTP.")
        print_access(port, None, show_code=False); return 0
    if args.show:
        print_access(port, fresh)
        return 0

    # TLS: partial config fails startup, never silently plain HTTP.
    tls_cert, tls_key = args.tls_cert, args.tls_key
    if bool(tls_cert) != bool(tls_key):
        print("TLS requires both --tls-cert and --tls-key", file=sys.stderr)
        return 2
    if not tls_cert and cfg.get("tls_enabled"):
        tls_cert, tls_key = tls_paths(cfg)
        if not (os.path.isfile(tls_cert) and os.path.isfile(tls_key)):
            print("TLS is enabled but certificate/key files are missing",
                  file=sys.stderr)
            return 2
    elif tls_cert and not (os.path.isfile(tls_cert)
                           and os.path.isfile(tls_key)):
        print("TLS certificate/key files are missing", file=sys.stderr)
        return 2

    # Bind BEFORE starting workers.
    try:
        httpd = PanelHTTPServer((args.bind, port), Handler)
    except OSError as e:
        print("could not bind %s:%d (%s)" % (args.bind, port,
                                             type(e).__name__),
              file=sys.stderr)
        return 2
    scheme = "http"
    if tls_cert and tls_key:
        try:
            ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            ctx.minimum_version = ssl.TLSVersion.TLSv1_2
            ctx.load_cert_chain(tls_cert, tls_key)
            httpd.socket = ctx.wrap_socket(httpd.socket, server_side=True)
        except (OSError, ssl.SSLError):
            print("could not load TLS certificate/key", file=sys.stderr)
            httpd.server_close()
            return 2
        scheme = "https"
    _listener.update(port=port, bind=args.bind, tls=(scheme == "https"))

    def _shutdown(signum, frame):
        close_all_terminals()
        threading.Thread(target=httpd.shutdown, daemon=True).start()
    try:
        signal.signal(signal.SIGTERM, _shutdown)
        signal.signal(signal.SIGINT, _shutdown)
    except (ValueError, OSError):
        pass

    start_history_sampler()
    start_auto_ping()
    start_terminal_reaper()
    if fresh:
        print_access(port, fresh)   # first creation only
    print("Outbound Panel v%s listening on %s://%s:%d "
          "(use --show for URL and login code)"
          % (VERSION, scheme, args.bind, port), flush=True)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        close_all_terminals()
        httpd.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
