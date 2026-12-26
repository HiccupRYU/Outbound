#!/bin/bash
# Outbound installer: writes the CLI below, then installs it.
if ! sudo tee /usr/local/bin/wg-manager.new > /dev/null << 'MAIN_EOF'
#!/bin/bash
# ==================================================
# Outbound - original "signal" CLI (fixed theme)
# + Web Panel (menu 7 / webpanel): Liquid Glass panel on port 7788
# The CLI look is Outbound's own: /\ mark, 01 - rows, plain aligned status rows,
# bold white / blue / gray, red for danger only. No Theme menu.
# Web panel: Liquid Glass UI, AGPL-3.0.
# ==================================================

OUTBOUND_VERSION="2.0.1"
WG_DIR="/etc/wireguard"
ADD_DIR="/root/wg-add"
IMPORT_DIR="$ADD_DIR"
REPLACE_DIR="/root/wg-replace"
IP_CACHE="$WG_DIR/.ip-country-cache"
IP_FILE="$WG_DIR/.server-ip"
TEST_TABLE=1999

export LC_ALL=C.UTF-8 LANG=C.UTF-8 2>/dev/null
# nullglob: filename arrays below are empty (not a literal pattern) when
# nothing matches, so names with spaces/globs are never word-split.
shopt -s nullglob
# NOTE: no mkdir here - the root check at ENTRY runs first.

# ==================================================
# PALETTE (fixed Outbound style: bold white primary, blue accent,
# gray secondary, red only for errors / danger / Uninstall. No green.)
# ==================================================
NC=$'\033[0m'
shopt -s extglob
# clear = screen + scrollback (so no trace of a finished section is left behind)
clear() { [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && printf '\033[H\033[2J\033[3J'; }
RED=$'\033[31m'; WHITE=$'\033[1m\033[37m'; GRAY=$'\033[90m'
GREEN=$WHITE; YELLOW=$WHITE; LIGHT=$'\033[37m'
BLUE=$'\033[1m\033[38;5;75m'; BLUEDIM=$'\033[38;5;67m'
PINK=$WHITE; BRED=$'\033[1m\033[31m'
# no colour codes into pipes/files, and honour NO_COLOR
if [ ! -t 1 ] || [ -n "${NO_COLOR:-}" ]; then
  NC=""; RED=""; WHITE=""; GRAY=""; GREEN=""; YELLOW=""; LIGHT=""
  BLUE=""; BLUEDIM=""; PINK=""; BRED=""
fi

# terminal width (clamped so it looks good on phones and desktops)
COLS=$(tput cols 2>/dev/null); [[ "$COLS" =~ ^[0-9]+$ ]] || COLS=80
[ "$COLS" -gt 100 ] && COLS=100
[ "$COLS" -lt 40 ] && COLS=40

W_PING=14
W_BEST=28

# ==================================================
# BASIC HELPERS
# ==================================================
pause() {
  echo ""
  local _p=""
  IFS= read -r -p "${GRAY}Press Enter to continue...${NC}" _p || return 0
}
# prompt_read VAR PROMPT: read one line (read -r). Returns 2 on EOF so
# mutating prompts abort instead of treating EOF like pressing Enter.
prompt_read() {
  local __v=""
  if ! IFS= read -r -p "$2" __v; then
    printf -v "$1" '%s' ""
    return 2
  fi
  printf -v "$1" '%s' "$__v"
}
# menu_prompt [main|MAX]: main menu prompt is bold white "Select an option:";
# submenu prompt is bold white "Enter your choice (0 to go back): ".
menu_prompt() {
  if [ "$1" = "main" ]; then
    printf '%sSelect an option:%s ' "$WHITE" "$NC"
  else
    printf '%sEnter your choice (0 to go back):%s ' "$WHITE" "$NC"
  fi
}
# invalid_choice MAX : the one invalid-input message for every menu
invalid_choice() {
  printf '%sInvalid choice. Enter a number between 1 and %s (or 0).%s\n' "${BRED:-$RED}" "$1" "$NC"
}
# ==================================================
# ARROW-KEY MENU NAVIGATION (TTY only)
# ui_item/ui_cmd record each printed row in NAV_ITEMS; _choice_loop then
# redraws the rows in place with a highlighted bar and reads raw keys:
# Up/Down (or j/k) move, Enter selects, digits jump/select, 0/Esc/q go
# back, typing letters shows the typed input after the prompt (word
# commands still work, invalid input shows the invalid-choice line).
# Non-TTY / pipe / NO_COLOR: rows are never redrawn and the old numbered
# prompt runs exactly as before.
# ==================================================
NAV_ITEMS=()
_NAV_STTY=""; _NAV_INTR=0; _NAV_EXTRA=0
# nav_add KEY LABEL DESC [DANGER]
nav_add() {
  [ -n "$1" ] || return 0
  NAV_ITEMS+=("$1"$'\x1f'"$2"$'\x1f'"$3"$'\x1f'"${4:-0}")
}
# nav_draw SELINDEX BUF ERR PROMPT EMPTY_OK : redraw rows + blank + prompt.
# Cursor must be at the start of the first row line; ends after the prompt.
nav_draw() {
  local sel="$1" buf="$2" err="$3" prompt="$4" empty_ok="$5"
  local w=$(( COLS - 2 )); [ "$w" -gt 76 ] && w=76; [ "$w" -lt 30 ] && w=30
  local labw=18 brw=3 i k l d danger
  for i in "${!NAV_ITEMS[@]}"; do
    IFS=$'\x1f' read -r k l d danger <<< "${NAV_ITEMS[$i]}"
    [ -n "$k" ] && [ ${#l} -gt $labw ] && labw=${#l}
    [ -n "$k" ] && [ $(( ${#k} + 2 )) -gt $brw ] && brw=$(( ${#k} + 2 ))
  done
  [ $labw -gt 24 ] && labw=24
  local bg=$'\033[48;5;234m' bracket pl pd plain pad lc
  for i in "${!NAV_ITEMS[@]}"; do
    IFS=$'\x1f' read -r k l d danger <<< "${NAV_ITEMS[$i]}"
    if [ -z "$k" ]; then printf '\r\033[K\n'; continue; fi
    printf -v bracket "%${brw}s" "[$k]"
    l="${l:0:$labw}"; printf -v pl "%-${labw}s" "$l"
    local avail=$(( w - 2 - brw - 1 - labw - 2 ))
    [ $avail -lt 0 ] && avail=0
    pd="${d:0:$avail}"
    plain="  ${bracket} ${pl}  ${pd}"
    pad=$(( w - ${#plain} )); [ $pad -lt 0 ] && pad=0
    lc="$LIGHT"; [ "$danger" = "1" ] && lc="$RED"
    if [ "$i" -eq "$sel" ]; then
      [ "$danger" = "1" ] || lc="$WHITE"
      printf '\r\033[K%s%s▎%s%s %s%s%s %s%s%s  %s%s%s%*s%s\n' \
        "$bg" "$BLUE" "$NC" "$bg" "$BLUE" "$bracket" "$NC$bg" \
        "$lc" "$pl" "$NC$bg" "$GRAY" "$pd" "$NC$bg" "$pad" "" "$NC"
    else
      printf '\r\033[K  %s%s%s %s%s%s  %s%s%s%*s\n' \
        "${BLUEDIM:-$GRAY}" "$bracket" "$NC" "$lc" "$pl" "$NC" \
        "$GRAY" "$pd" "$NC" "$pad" ""
    fi
  done
  printf '\r\033[K\n'
  # prompt is one line now; a long error/typed buffer may wrap it, so
  # remember the extra line(s) for the cursor-up in _nav_choice
  local plain total=0
  plain=$(printf '%s' "$prompt" | sed 's/\x1b\[[0-9;]*m//g')
  if [ -n "$err" ]; then total=$(( ${#plain} + ${#err} ))
  elif [ -n "$buf" ]; then total=$(( ${#plain} + ${#buf} ))
  elif [ "$COLS" -ge 72 ]; then total=$(( ${#plain} + 38 )); fi
  _NAV_EXTRA=0
  [ "$total" -gt "$COLS" ] && _NAV_EXTRA=$(( (total - 1) / COLS ))
  if [ -n "$err" ]; then
    printf '\r\033[K%s%s%s%s' "$prompt" "${BRED:-$RED}" "$err" "$NC"
  elif [ -n "$buf" ]; then
    printf '\r\033[K%s%s' "$prompt" "$buf"
  elif [ "$COLS" -ge 72 ]; then
    printf '\r\033[K%s%s↑↓ move · Enter select · type a command%s' \
      "$prompt" "$GRAY" "$NC"
  else
    printf '\r\033[K%s' "$prompt"
  fi
}
# _nav_finish VAR VALUE : restore terminal/trap, leave cursor on a new line
_nav_finish() {
  [ -n "$_NAV_STTY" ] && stty "$_NAV_STTY" 2>/dev/null
  _NAV_STTY=""
  printf '\033[?25h'
  _restore_traps _NAVTRAP
  printf '\n'
  printf -v "$1" '%s' "$2"
}
# _nav_choice VAR MAX EMPTY_OK PROMPT [WORD...] : arrow-key choice.
# Returns 0 when handled, 2 to fall back to the typed prompt loop.
_nav_choice() {
  local __var="$1" __max="$2" __empty_ok="$3" __prompt="$4"; shift 4
  [ -t 0 ] && [ -t 1 ] && [ -z "${NO_COLOR:-}" ] || return 2
  [ ${#NAV_ITEMS[@]} -gt 0 ] || return 2
  local __lines; __lines=$(tput lines 2>/dev/null); [[ "$__lines" =~ ^[0-9]+$ ]] || __lines=24
  [ $(( ${#NAV_ITEMS[@]} + 5 )) -le "$__lines" ] || return 2
  local __idx=() __i __k __l __d __danger
  for __i in "${!NAV_ITEMS[@]}"; do
    IFS=$'\x1f' read -r __k __l __d __danger <<< "${NAV_ITEMS[$__i]}"
    [ -n "$__k" ] && __idx+=("$__i")
  done
  [ ${#__idx[@]} -gt 0 ] || return 2
  local __sel=0 __buf="" __err="" __key __rest __rc __w __back="" __last=0 __now=0
  [ "$__empty_ok" = "1" ] || __back="0"
  _NAV_INTR=0
  _save_traps _NAVTRAP
  trap '_NAV_INTR=INT' INT
  trap '_NAV_INTR=TERM' TERM
  trap '_NAV_INTR=TSTP' TSTP
  trap '[ -n "$_NAV_STTY" ] && stty "$_NAV_STTY" 2>/dev/null; printf "\033[?25h"' EXIT
  _NAV_STTY=$(stty -g 2>/dev/null)
  stty -echo -icanon min 1 time 0 2>/dev/null
  printf '\033[?25l' 
  # cursor sits after the blank line below the rows: step back over them
  printf '\033[%dA' $(( ${#NAV_ITEMS[@]} + 1 ))
  local __dirty=1
  while true; do
    if [ $__dirty -eq 1 ]; then
      nav_draw "${__idx[$__sel]}" "$__buf" "$__err" "$__prompt" "$__empty_ok"
      __err=""; __dirty=0
    fi
    # timed read: bash defers an INT trap set inside a function while a
    # plain read blocks, so poll and check the flag between reads
    IFS= read -rsn1 -t 0.25 __key; __rc=$?
    if [ "$_NAV_INTR" = "TSTP" ]; then
      # restore the terminal, stop, then re-enter raw mode on resume
      _NAV_INTR=0
      [ -n "$_NAV_STTY" ] && stty "$_NAV_STTY" 2>/dev/null
      printf '\033[?25h\n'
      trap - TSTP; kill -STOP $$ 2>/dev/null
      trap '_NAV_INTR=TSTP' TSTP
      _NAV_STTY=$(stty -g 2>/dev/null)
      stty -echo -icanon min 1 time 0 2>/dev/null
      printf '\033[?25l\033[%dA' $(( ${#NAV_ITEMS[@]} + 1 ))
      __dirty=1; continue
    fi
    if [ -n "$_NAV_INTR" ] && [ "$_NAV_INTR" != "0" ]; then
      _nav_finish "$__var" "$__back"; return 0
    fi
    [ $__rc -gt 128 ] && continue
    if [ $__rc -ne 0 ]; then
      _nav_finish "$__var" "$__back"; return 0
    fi
    __dirty=1
    case "$__key" in
      $'\033')
        __rest=""
        IFS= read -rsn2 -t 0.05 __rest 2>/dev/null
        case "$__rest" in
          '[A'|'OA') __buf=""; __sel=$(( (__sel - 1 + ${#__idx[@]}) % ${#__idx[@]} )) ;;
          '[B'|'OB') __buf=""; __sel=$(( (__sel + 1) % ${#__idx[@]} )) ;;
          '[H'|'OH') __buf=""; __sel=0 ;;
          '[F'|'OF') __buf=""; __sel=$(( ${#__idx[@]} - 1 )) ;;
          '[5') IFS= read -rsn1 -t 0.05 __key 2>/dev/null; __buf=""; __sel=0 ;;
          '[6') IFS= read -rsn1 -t 0.05 __key 2>/dev/null; __buf=""; __sel=$(( ${#__idx[@]} - 1 )) ;;
          '') if [ -n "$__buf" ]; then __buf=""; else _nav_finish "$__var" "$__back"; return 0; fi ;;
          *) ;;
        esac
        ;;
      ''|$'\n'|$'\r')
        if [ -z "$__buf" ]; then
          IFS=$'\x1f' read -r __k __l __d __danger <<< "${NAV_ITEMS[${__idx[$__sel]}]}"
          _nav_finish "$__var" "$__k"; return 0
        fi
        if [ "$__buf" = "0" ]; then _nav_finish "$__var" "0"; return 0; fi
        if [[ "$__buf" =~ ^[0-9]+$ ]] && [ "${#__buf}" -le 9 ] \
           && [ "$((10#$__buf))" -ge 1 ] && [ "$((10#$__buf))" -le "$__max" ]; then
          _nav_finish "$__var" "$((10#$__buf))"; return 0
        fi
        for __w in "$@"; do
          if [ "$__buf" = "$__w" ]; then _nav_finish "$__var" "$__buf"; return 0; fi
        done
        __err="Invalid choice. Enter a number between 1 and $__max (or 0)."
        __buf=""
        ;;
      $'\177'|$'\010') __buf="${__buf%?}" ;;
      [0-9])
        # A digit jumps the highlight to that numbered option at once;
        # Enter then selects the highlighted row. With 10+ options,
        # digits typed in quick succession accumulate (1 then 1 = 11);
        # a pause starts a fresh number.
        if [ -z "$__buf" ] && [ "$__key" = "0" ]; then
          _nav_finish "$__var" "0"; return 0
        fi
        [[ "$__buf" =~ ^[0-9]*$ ]] || __buf=""
        __now="${EPOCHREALTIME/./}"
        if [ "$__max" -le 9 ] || [ -z "$__buf" ] \
           || [ $(( __now - __last )) -gt 800000 ]; then
          __buf="$__key"
        else
          __buf="${__buf}${__key}"
        fi
        __last="$__now"
        if [ "$((10#$__buf))" -ge 1 ] && [ "$((10#$__buf))" -le "$__max" ]; then
          for __i in "${!__idx[@]}"; do
            IFS=$'\x1f' read -r __k __l __d __danger <<< "${NAV_ITEMS[${__idx[$__i]}]}"
            [ "$__k" = "$((10#$__buf))" ] && __sel=$__i
          done
        else
          __err="Invalid choice. Enter a number between 1 and $__max (or 0)."
          __buf=""
        fi
        ;;
      [a-zA-Z-])
        if [ -z "$__buf" ] || [[ "$__buf" =~ ^[0-9]+$ ]]; then
          case "$__key" in
            j) __buf=""; __sel=$(( (__sel + 1) % ${#__idx[@]} )) ;;
            k) __buf=""; __sel=$(( (__sel - 1 + ${#__idx[@]}) % ${#__idx[@]} )) ;;
            q) _nav_finish "$__var" "$__back"; return 0 ;;
            *)
              # single-letter item keys (a/b/x): jump highlight, Enter selects
              __buf="$__key"
              for __i in "${!__idx[@]}"; do
                IFS=$'\x1f' read -r __k __l __d __danger <<< "${NAV_ITEMS[${__idx[$__i]}]}"
                [ "$__k" = "$__key" ] && __sel=$__i
              done
              ;;
          esac
        else
          __buf="${__buf}${__key}"
        fi
        ;;
      *) ;;
    esac
    printf '\033[%dA' $(( ${#NAV_ITEMS[@]} + 1 + _NAV_EXTRA ))
  done
}
# _choice_loop VAR MAX ALLOW_EMPTY PROMPT [WORD...] : prompt until a valid
# choice: 0, empty (when allowed = back), a number 1..MAX, or a listed word
# command. Anything else prints the invalid-choice line and re-prompts in
# place (no pause, no menu redraw):
#   Enter your choice (0 to go back):
#   Invalid choice. Enter a number between 1 and 3 (or 0).
#   Enter your choice (0 to go back):
_choice_loop() {
  local __var="$1" __max="$2" __empty_ok="$3" __prompt="$4"; shift 4
  if _nav_choice "$__var" "$__max" "$__empty_ok" "$__prompt" "$@"; then
    NAV_ITEMS=(); return
  fi
  NAV_ITEMS=()
  local __val __w
  while true; do
    if ! IFS= read -r -p "$__prompt" __val; then
      printf -v "$__var" '%s' "0"; return
    fi
    if [ -z "$__val" ]; then
      if [ "$__empty_ok" = "1" ]; then printf -v "$__var" '%s' ""; return; fi
    elif [ "$__val" = "0" ]; then
      printf -v "$__var" '%s' "0"; return
    elif [[ "$__val" =~ ^[0-9]+$ ]] && [ "${#__val}" -le 9 ] && [ "$((10#$__val))" -ge 1 ] && [ "$((10#$__val))" -le "$__max" ]; then
      printf -v "$__var" '%s' "$((10#$__val))"; return
    else
      for __w in "$@"; do
        if [ "$__val" = "$__w" ]; then printf -v "$__var" '%s' "$__val"; return; fi
      done
    fi
    invalid_choice "$__max"
  done
}
# read_choice VAR MAX [WORD...] : submenu choice (Enter/0 = back)
read_choice() {
  local __var="$1" __max="$2"; shift 2
  _choice_loop "$__var" "$__max" 1 "$(menu_prompt "$__max")" "$@"
}
# bp_confirm QUESTION : confirm prompt "? Are You Sure (y/N): "
bp_confirm() { local a=""; prompt_read a "  ${WHITE}?${NC} ${LIGHT}$1 ${GRAY}(y/N)${NC}${LIGHT}: ${NC}" || return 1; [[ "$a" =~ ^[Yy]$ ]]; }
# stat_row LABEL VALUE [VALUECOLOUR] : plain aligned row "  Label        value"
stat_row() { printf '  %s%-13s%s%s%s%s\n' "$GRAY" "$1" "$NC" "${3:-$WHITE}" "$2" "$NC"; }
# spin/bg: live progress indicator for commands that currently run silently
# (ported from Nexia's UI, recolored to wgm's own palette: PINK spinner,
# bold-white checkmark). bg() also returns the real exit status of the command.
# term_guard_on / off: while an animation runs, typed keys must not echo
# (an echoed Enter moves the cursor and smears the animation). Whatever was
# typed meanwhile is discarded, and the terminal is always restored.
TG_STTY=""; TG_OLDTRAPS=""
# term_guard_on/off: while an animation runs, typed keys must not echo.
# Traps for INT/TERM/TSTP/EXIT are installed by simple_wait/_nav_choice;
# term_guard_off itself always restores stty + cursor and is idempotent.
term_guard_on() {
  if [ -t 0 ]; then TG_STTY=$(stty -g 2>/dev/null); stty -echo -icanon 2>/dev/null; fi
  printf '\033[?25l'
}
term_guard_off() {
  if [ -t 0 ] && [ -n "$TG_STTY" ]; then
    local i k
    for ((i=0; i<200; i++)); do IFS= read -rsn1 -t 0.001 k 2>/dev/null || break; done
    stty "$TG_STTY" 2>/dev/null
  fi
  TG_STTY=""
  printf '\033[?25h'
}
# _save_traps VARPREFIX / _restore_traps VARPREFIX: save+restore the
# INT TERM TSTP EXIT traps around nav/spinner raw-terminal sections.
_save_traps() {
  local sig
  for sig in INT TERM TSTP EXIT; do
    printf -v "${1}_${sig}" '%s' "$(trap -p "$sig")"
  done
}
_restore_traps() {
  local sig var val
  for sig in INT TERM TSTP EXIT; do
    var="${1}_${sig}"; val="${!var:-}"
    if [ -n "$val" ]; then eval "$val"; else trap - "$sig"; fi
  done
}
# result_ok/result_err MSG : single bold result line, marker + text
result_ok()  { printf '  %s▸%s %s%s%s\n' "$WHITE" "$NC" "$WHITE" "$1" "$NC"; }
result_err() { printf '  %s✗%s %s%s%s\n' "$RED" "$NC" "${BRED:-$RED}" "$1" "$NC"; }
bg() {
  local msg="$1"; shift
  ( "$@" >/dev/null 2>&1 ) &
  local pid=$!
  simple_wait "$pid" "$msg"
  local swrc=$?
  if [ $swrc -eq 130 ] || [ $swrc -eq 143 ]; then
    printf "  ${YELLOW}✗${NC}  %s (cancelled)\n" "$msg"
    return $swrc
  fi
  wait "$pid"
  local rc=$?
  # no final line: the caller prints one result line
  return $rc
}

# get_field FILE KEY: first KEY = value, inline comments (# or ;) stripped.
# (WireGuard values - keys, addresses, endpoints - never contain # or ;.)
get_field() {
  grep -im1 "^[[:space:]]*$2[[:space:]]*=" "$1" 2>/dev/null | cut -d= -f2- | tr -d '\r' \
    | sed -E 's/[[:space:]]*[#;].*$//; s/^[[:space:]]*//; s/[[:space:]]*$//'
}
# count_sections FILE NAME: number of [NAME] section headers
count_sections() {
  grep -ciE "^[[:space:]]*\[$2\][[:space:]]*([#;].*)?$" "$1" 2>/dev/null || true
}
# validate_key: a WireGuard key is 32 bytes = 44-char base64 with one "=" pad
validate_key() { [[ "$1" =~ ^[A-Za-z0-9+/]{43}=$ ]]; }

# validate_name: interface names must be safe for the kernel (max 15 chars,
# IFNAMSIZ limit) and safe for use unquoted in sed/grep patterns and loops
# elsewhere in this script (no spaces or shell-special characters).
validate_name() {
  local n="$1"
  [[ "$n" =~ ^[a-zA-Z0-9_-]+$ ]] || return 1
  case "$n" in -*) return 1 ;; esac
  [ ${#n} -le 15 ] || return 1
  case "$n" in wgtest|lo) return 1 ;; esac
  return 0
}

# valid_mark N: routing table/fwmark we allocate: 1-250 only. 0 and the
# kernel-reserved 253 (default) / 254 (main) / 255 (local) - and anything
# above 250, non-numeric or huge - are refused everywhere a mark is used.
valid_mark() {
  [[ "$1" =~ ^[0-9]{1,3}$ ]] || return 1
  local n=$((10#$1))
  [ "$n" -ge 1 ] && [ "$n" -le 250 ]
}
# valid_port N: 1-65535, huge integers rejected before any arithmetic
valid_port() {
  [[ "$1" =~ ^[0-9]{1,5}$ ]] || return 1
  local n=$((10#$1))
  [ "$n" -ge 1 ] && [ "$n" -le 65535 ]
}
# valid_ipv4 IP: four octets, each 0-255
valid_ipv4() {
  local ip="$1" o
  [[ "$ip" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]] || return 1
  local IFS='.'
  for o in $ip; do [ $((10#$o)) -le 255 ] || return 1; done
  return 0
}
# valid_ipv6 IP: hex groups with at most one "::" compression
valid_ipv6() {
  local ip="$1" g n=0
  [[ "$ip" == *:* ]] || return 1
  case "$ip" in *:::*|*::*::*) return 1 ;; esac
  [[ "$ip" =~ ^[0-9A-Fa-f:]+$ ]] || return 1
  local IFS=':'
  for g in $ip; do
    [ -z "$g" ] && continue
    [[ "$g" =~ ^[0-9A-Fa-f]{1,4}$ ]] || return 1
    n=$((n+1))
  done
  if [[ "$ip" == *::* ]]; then [ "$n" -le 7 ]; else [ "$n" -eq 8 ]; fi
}
# valid_cidr ADDR[/PREFIX]: IPv4 /0-32 or IPv6 /0-128
valid_cidr() {
  local a="$1" ip="${1%%/*}" pfx=""
  if [[ "$a" == */* ]]; then
    pfx="${a##*/}"
    [[ "$pfx" =~ ^[0-9]{1,3}$ ]] || return 1
  fi
  if [[ "$ip" == *:* ]]; then
    valid_ipv6 "$ip" || return 1
    [ -z "$pfx" ] || [ $((10#$pfx)) -le 128 ]
  else
    valid_ipv4 "$ip" || return 1
    [ -z "$pfx" ] || [ $((10#$pfx)) -le 32 ]
  fi
}
# valid_address_list "a/32, b::1/128": every entry a valid CIDR
valid_address_list() {
  local list="$1" part
  [ -n "$list" ] || return 1
  local IFS=','
  for part in $list; do
    part="${part//[[:space:]]/}"
    [ -n "$part" ] || return 1
    valid_cidr "$part" || return 1
  done
  return 0
}
# valid_hostname HOST
valid_hostname() {
  [[ "$1" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$ ]]
}

# ---- flock around mutating operations / table allocation -------------
# Re-entrant (depth counter) so nested calls (add -> import) do not
# deadlock; a second CLI/panel-side process waits instead of racing.
WGM_LOCK_FILE="$WG_DIR/.wgm.lock"
_WGM_LOCK_DEPTH=0
wgm_lock() {
  if [ "$_WGM_LOCK_DEPTH" -gt 0 ]; then _WGM_LOCK_DEPTH=$((_WGM_LOCK_DEPTH+1)); return 0; fi
  command -v flock >/dev/null 2>&1 || { echo "flock is required but not found" >&2; return 1; }
  mkdir -p "$WG_DIR" || return 1
  exec 9>>"$WGM_LOCK_FILE" || return 1
  if ! flock 9; then exec 9>&-; return 1; fi
  _WGM_LOCK_DEPTH=1
}
wgm_unlock() {
  [ "$_WGM_LOCK_DEPTH" -gt 0 ] || return 0
  _WGM_LOCK_DEPTH=$((_WGM_LOCK_DEPTH-1))
  if [ "$_WGM_LOCK_DEPTH" -eq 0 ]; then flock -u 9 2>/dev/null; exec 9>&-; fi
  return 0
}

# collect_tunnel_confs: TUNNEL_CONFS array (nullglob, spaces/globs safe),
# every tunnel .conf except the transient wgtest.conf
TUNNEL_CONFS=()
collect_tunnel_confs() {
  TUNNEL_CONFS=()
  local f
  for f in "$WG_DIR"/*.conf; do
    [ -f "$f" ] || continue
    [ "$(basename "$f")" = "wgtest.conf" ] && continue
    TUNNEL_CONFS+=("$f")
  done
}
# tunnel_state NAME: sets TS_UP / TS_ENABLED from the live system
tunnel_state() {
  TS_UP=0; TS_ENABLED=0
  ip link show "$1" >/dev/null 2>&1 && TS_UP=1
  systemctl is-enabled --quiet "wg-quick@$1" 2>/dev/null && TS_ENABLED=1
  return 0
}
# restore_tunnel_state NAME WAS_UP WAS_ENABLED: bring back exactly the
# prior up/enabled state (never enable a tunnel that was disabled).
restore_tunnel_state() {
  local name="$1" was_up="$2" was_en="$3" rc=0
  if [ "$was_up" = "1" ]; then
    if [ "$was_en" = "1" ]; then bring_up "$name" || rc=1
    else bring_up "$name" noenable || rc=1; fi
  else
    if ip link show "$name" >/dev/null 2>&1; then wg-quick down "$name" >/dev/null 2>&1 || rc=1; fi
    if [ "$was_en" = "1" ]; then systemctl enable "wg-quick@$name" >/dev/null 2>&1 || rc=1
    else systemctl disable "wg-quick@$name" >/dev/null 2>&1 || true; fi
  fi
  return $rc
}
# unique_file DIR PREFIX SUFFIX: print a fresh, unused path (mktemp)
unique_file() {
  local d="$1" p="$2" suf="$3" f
  mkdir -p "$d" || return 1
  f=$(mktemp "$d/${p}$(date +%Y%m%d%H%M%S)-XXXXXX${suf}") || return 1
  printf '%s' "$f"
}

# ==================================================
# TABLE HELPERS
# ==================================================
find_free_table() {
  local t used="" f m
  used=$(ip rule show 2>/dev/null | grep -oP 'lookup \K[0-9]+' | sort -un | tr '\n' ' ')
  collect_tunnel_confs
  for f in "${TUNNEL_CONFS[@]}"; do
    m=$(grep -oP 'fwmark \K[0-9]+' "$f" 2>/dev/null | head -1)
    if valid_mark "$m"; then used="$used $((10#$m))"; fi
  done
  for t in $(seq 1 250); do
    case " $used " in
      *" $t "*) continue ;;
      *) echo "$t"; return 0 ;;
    esac
  done
  return 1
}

get_mark() {
  local conf="$1" m
  m=$(grep -oP 'fwmark \K[0-9]+' "$conf" 2>/dev/null | head -1)
  if valid_mark "$m"; then echo "$((10#$m))"; return; fi
  m=$(grep -oP '^PostUp = ip route add .* table \K[0-9]+' "$conf" 2>/dev/null | head -1)
  if valid_mark "$m"; then echo "$((10#$m))"; return; fi
  m=$(grep -oP '^[[:space:]]*Table[[:space:]]*=[[:space:]]*\K[0-9]+' "$conf" 2>/dev/null | head -1)
  if valid_mark "$m"; then echo "$((10#$m))"; return; fi
  echo ""
}

# list_tunnel_confs: print tunnel confs, one per line (legacy helper;
# callers that handle filenames use collect_tunnel_confs + the array)
list_tunnel_confs() {
  collect_tunnel_confs
  local f
  for f in "${TUNNEL_CONFS[@]}"; do printf '%s\n' "$f"; done
}

# ==================================================
# TABLE STATUS
# ==================================================
# ==================================================
# BYTES / HANDSHAKE
# ==================================================
# human_bytes: converts a raw byte count into a human-readable unit.
# Uses bc for the loop comparison (not bash's integer-only [ -ge ]) because
# after the first division the value becomes a decimal (e.g. "5242880.0"),
# and bash's [ -ge ] errors out / silently stops on non-integer strings.
human_bytes() {
  local b="$1"
  if ! [[ "$b" =~ ^[0-9]+$ ]] || [ "$b" = "0" ]; then echo "0 B"; return; fi
  if [ "${#b}" -gt 18 ]; then echo "${b} B"; return; fi
  local units=("B" "KB" "MB" "GB" "TB")
  local i=0 whole=$b rem=0
  while [ "$whole" -ge 1024 ] && [ $i -lt 4 ]; do
    rem=$(( whole % 1024 )); whole=$(( whole / 1024 )); ((i++))
  done
  if [ $i -eq 0 ]; then echo "${b} B"; else echo "${whole}.$(( rem * 10 / 1024 )) ${units[$i]}"; fi
}

get_handshake_ts() { wg show "$1" latest-handshakes 2>/dev/null | awk 'NR==1 && $2 ~ /^[0-9]+$/ {print $2}'; }

hs_color() {
  local ts="$1"
  if [ -z "$ts" ] || [ "$ts" = "0" ]; then echo "${RED}never${NC}"; return; fi
  local now diff text
  now=$(date +%s); diff=$(( now - ts )); [ "$diff" -lt 0 ] && diff=0
  if [ $diff -lt 60 ]; then text="${diff}s"
  elif [ $diff -lt 3600 ]; then text="$(( diff / 60 ))m"
  else text="$(( diff / 3600 ))h"; fi
  if [ $diff -lt 60 ]; then echo "${GREEN}${text}${NC}"
  elif [ $diff -lt 180 ]; then echo "${YELLOW}${text}${NC}"
  else echo "${RED}${text}${NC}"; fi
}

hs_full() {
  local ts="$1"
  if [ -z "$ts" ] || [ "$ts" = "0" ]; then echo "${RED}never${NC}"; return; fi
  echo "$(hs_color "$ts")${GRAY} ago${NC}"
}

ping_color() {
  local ms="$1"
  if ! [[ "$ms" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then echo "${GRAY}"; return; fi
  local i=${ms%.*}
  if [ "$i" -lt 50 ]; then echo "${GREEN}"
  elif [ "$i" -lt 100 ]; then echo "${YELLOW}"
  elif [ "$i" -lt 150 ]; then echo "${RED}"
  else echo "${RED}"; fi
}

# ==================================================
# SPEED / TOTAL
# ==================================================
get_total() {
  local line rx tx
  line=$(wg show "$1" transfer 2>/dev/null | head -1)
  if [ -z "$line" ]; then echo "--"; return; fi
  rx=$(echo "$line" | awk '{print $2}')
  tx=$(echo "$line" | awk '{print $3}')
  [[ "$rx" =~ ^[0-9]+$ ]] || rx=0
  [[ "$tx" =~ ^[0-9]+$ ]] || tx=0
  echo "${WHITE}$(human_bytes $rx)${NC} ${GRAY}↓${NC}  ${WHITE}$(human_bytes $tx)${NC} ${GRAY}↑${NC}"
}

# ==================================================
# COUNTRY
# ==================================================
get_country() {
  local ip="$1" cached cc last now fail="${IP_CACHE}.fail"
  if ! valid_ipv4 "$ip"; then echo "??"; return; fi
  [ -f "$IP_CACHE" ] || touch "$IP_CACHE" 2>/dev/null
  cached=$(grep -F "${ip}=" "$IP_CACHE" 2>/dev/null | grep -E '=[A-Za-z]{2}$' | tail -1 | cut -d= -f2)
  if [ -n "$cached" ]; then echo "$cached"; return; fi
  # a recent failure is not retried for 60 s (a dead ipinfo must not freeze the screens)
  now=$(date +%s)
  if [ -f "$fail" ]; then
    last=$(grep -F "${ip}=" "$fail" 2>/dev/null | tail -1 | cut -d= -f2)
    if [[ "$last" =~ ^[0-9]+$ ]] && [ $(( now - last )) -lt 60 ] && [ $(( now - last )) -ge 0 ]; then echo "??"; return; fi
  fi
  cc=$(curl -s --max-time 3 "https://ipinfo.io/$ip/country" 2>/dev/null | tr -d '\n')
  if [[ "$cc" =~ ^[A-Za-z]{2}$ ]]; then
    printf '%s=%s\n' "$ip" "$cc" >> "$IP_CACHE" 2>/dev/null
    echo "$cc"
  else
    printf '%s=%s\n' "$ip" "$now" >> "$fail" 2>/dev/null
    echo "??"
  fi
}

# ==================================================
# CONFIG MAKERS
# ==================================================
# parse_config SRC: shared validation/resolution for make_config and
# make_test_config. Sets PC_privkey PC_address PC_pubkey PC_endpoint
# PC_psk PC_endpoint_ip PC_addr4 PC_use6. Rejects multi-peer configs,
# bad keys/PSK, bad ports, bad IP octets/CIDRs and unresolvable hosts.
parse_config() {
  local src="$1"
  PC_privkey=""; PC_address=""; PC_pubkey=""; PC_endpoint=""; PC_psk=""
  PC_endpoint_ip=""; PC_addr4=""; PC_use6=0
  [ -f "$src" ] || { echo "Config file not found" >&2; return 1; }
  local npeer niface
  npeer=$(count_sections "$src" Peer); niface=$(count_sections "$src" Interface)
  [[ "$npeer" =~ ^[0-9]+$ ]] || npeer=0
  [[ "$niface" =~ ^[0-9]+$ ]] || niface=0
  if [ "$npeer" -gt 1 ]; then echo "Multi-peer configs are not supported (found $npeer [Peer] sections)" >&2; return 1; fi
  if [ "$npeer" -ne 1 ] || [ "$niface" -ne 1 ]; then echo "Config needs exactly one [Interface] and one [Peer]" >&2; return 1; fi
  PC_privkey=$(get_field "$src" "PrivateKey")
  PC_address=$(get_field "$src" "Address")
  PC_pubkey=$(get_field "$src" "PublicKey")
  PC_endpoint=$(get_field "$src" "Endpoint")
  PC_psk=$(get_field "$src" "PresharedKey")
  validate_key "$PC_privkey" || { echo "Bad PrivateKey" >&2; return 1; }
  validate_key "$PC_pubkey" || { echo "Bad PublicKey" >&2; return 1; }
  if [ -n "$PC_psk" ] && ! validate_key "$PC_psk"; then echo "Bad PresharedKey" >&2; return 1; fi
  [ -n "$PC_endpoint" ] || { echo "No endpoint" >&2; return 1; }
  valid_address_list "$PC_address" || { echo "Bad Address (IP/CIDR): $PC_address" >&2; return 1; }
  # first IPv4 address (for the test config's source rule)
  local part
  local IFS=','
  for part in $PC_address; do
    part="${part//[[:space:]]/}"; part="${part%%/*}"
    if valid_ipv4 "$part"; then PC_addr4="$part"; break; fi
  done
  unset IFS
  # IPv6: used only when the config carries an IPv6 address and this
  # server has IPv6 enabled; otherwise the IPv6 address is dropped.
  if [[ "$PC_address" == *:* ]]; then
    if v6_enabled; then
      PC_use6=1
    else
      local a4=""
      local IFS=','
      for part in $PC_address; do
        part="${part//[[:space:]]/}"
        [[ "$part" == *:* ]] || a4="${a4:+$a4,}$part"
      done
      unset IFS
      [ -n "$a4" ] || { echo "The config has only an IPv6 address, but IPv6 is disabled on this server" >&2; return 1; }
      PC_address="$a4"
      echo "IPv6 is disabled on this server: this tunnel will use IPv4 only" >&2
    fi
  fi
  # endpoint host:port - IPv4 or a hostname resolving to IPv4
  local ep_host ep_port
  case "$PC_endpoint" in
    \[*\]:*) echo "IPv6 endpoints are not supported" >&2; return 1 ;;
    *:*:*) echo "IPv6 endpoints are not supported" >&2; return 1 ;;
    *:* ) ;;
    *) echo "Endpoint needs host:port" >&2; return 1 ;;
  esac
  ep_host=${PC_endpoint%:*}; ep_port=${PC_endpoint##*:}
  valid_port "$ep_port" || { echo "Endpoint port must be 1-65535" >&2; return 1; }
  if [[ "$ep_host" =~ ^[0-9.]+$ ]]; then
    valid_ipv4 "$ep_host" || { echo "Bad endpoint IP: $ep_host" >&2; return 1; }
    PC_endpoint_ip="$ep_host"
  elif valid_hostname "$ep_host"; then
    PC_endpoint_ip=$(getent ahostsv4 "$ep_host" 2>/dev/null | awk 'NR==1{print $1}')
    valid_ipv4 "$PC_endpoint_ip" || { echo "Cannot resolve $ep_host" >&2; return 1; }
  else
    echo "Bad endpoint host: $ep_host" >&2; return 1
  fi
  return 0
}

make_config() {
  local name="$1" src="$2" mark="$3"
  validate_name "$name" || { echo "Bad tunnel name" >&2; return 1; }
  valid_mark "$mark" || { echo "Bad table/mark: $mark" >&2; return 1; }
  parse_config "$src" || return 1
  local privkey="$PC_privkey" address="$PC_address" pubkey="$PC_pubkey"
  local endpoint="$PC_endpoint" psk="$PC_psk" endpoint_ip="$PC_endpoint_ip" use6="$PC_use6"
  # create/truncate + lock down BEFORE any key material is written
  ( umask 077; : > "$WG_DIR/$name.conf" ) || return 1
  chmod 600 "$WG_DIR/$name.conf" || return 1
  {
    echo "[Interface]"
    echo "PrivateKey = $privkey"
    echo "Address = $address"
    echo "MTU = 1380"
    echo "Table = off"
    echo "PostUp = ip route replace blackhole 0.0.0.0/0 metric 4000 table $mark"
    echo "PostUp = ip route add 0.0.0.0/0 dev %i table $mark"
    echo "PostUp = while ip rule del fwmark $mark table $mark 2>/dev/null; do :; done; ip rule add fwmark $mark table $mark"
    if [ "$use6" -eq 1 ]; then
      echo "PostUp = ip -6 route replace blackhole ::/0 metric 4000 table $mark"
      echo "PostUp = ip -6 route add ::/0 dev %i table $mark"
      echo "PostUp = while ip -6 rule del fwmark $mark table $mark 2>/dev/null; do :; done; ip -6 rule add fwmark $mark table $mark"
    elif v6_enabled; then
      echo "PostUp = ip -6 route replace blackhole ::/0 metric 4000 table $mark"
      echo "PostUp = while ip -6 rule del fwmark $mark table $mark 2>/dev/null; do :; done; ip -6 rule add fwmark $mark table $mark"
    fi
    echo "PostUp = ip rule add to $endpoint_ip table main"
    echo "PreDown = ip rule del to $endpoint_ip table main"
    echo ""
    echo "[Peer]"
    echo "PublicKey = $pubkey"
    [ -n "$psk" ] && echo "PresharedKey = $psk"
    echo "Endpoint = $endpoint"
    echo "AllowedIPs = 0.0.0.0/0, ::/0"
    echo "PersistentKeepalive = 15"
  } >> "$WG_DIR/$name.conf" || return 1
  chmod 600 "$WG_DIR/$name.conf" || return 1
  return 0
}

# cleanup_wgtest: down + remove the transient test tunnel (trap-safe)
cleanup_wgtest() {
  wg-quick down wgtest >/dev/null 2>&1
  rm -f "$WG_DIR/wgtest.conf"
  if valid_mark "${TEST_TABLE:-}" || [ "${TEST_TABLE:-}" = "1999" ]; then
    ip route flush table "$TEST_TABLE" >/dev/null 2>&1
    local _i=0
    while [ $_i -lt 20 ] && ip rule del from 0.0.0.0/0 table "$TEST_TABLE" pref 1000 2>/dev/null; do _i=$((_i+1)); done
  fi
  return 0
}

make_test_config() {
  local name="$1" src="$2" table="$3"
  [ "$name" = "wgtest" ] || validate_name "$name" || return 1
  [[ "$table" =~ ^[0-9]{1,4}$ ]] || return 1
  parse_config "$src" 2>/dev/null || return 1
  [ -n "$PC_addr4" ] || return 1
  ( umask 077; : > "$WG_DIR/$name.conf" ) || return 1
  chmod 600 "$WG_DIR/$name.conf" || return 1
  {
    echo "[Interface]"
    echo "PrivateKey = $PC_privkey"
    echo "Address = $PC_address"
    echo "MTU = 1280"
    echo "Table = off"
    echo "PostUp = ip route add 0.0.0.0/0 dev %i table $table"
    echo "PostUp = ip rule add from $PC_addr4 table $table pref 1000"
    echo "PostUp = ip rule add to $PC_endpoint_ip table main pref 1001"
    echo "PreDown = ip rule del to $PC_endpoint_ip table main pref 1001"
    echo "PreDown = ip rule del from $PC_addr4 table $table pref 1000"
    echo ""
    echo "[Peer]"
    echo "PublicKey = $PC_pubkey"
    [ -n "$PC_psk" ] && echo "PresharedKey = $PC_psk"
    echo "Endpoint = $PC_endpoint"
    echo "AllowedIPs = 0.0.0.0/0, ::/0"
    echo "PersistentKeepalive = 15"
  } >> "$WG_DIR/$name.conf" || return 1
  chmod 600 "$WG_DIR/$name.conf" || return 1
  return 0
}

# bring_up NAME [noenable]: start a tunnel; enables at boot unless
# "noenable" (preserving a previously disabled state).
bring_up() {
  local name="$1" conf="$WG_DIR/$name.conf" noenable="${2:-}"
  validate_name "$name" || return 1
  local mark
  mark=$(get_mark "$conf")
  if ip link show "$name" >/dev/null 2>&1; then
    wg-quick down "$name" >/dev/null 2>&1 || return 1
  fi
  if [ -n "$mark" ] && ! grep -q blackhole "$conf" 2>/dev/null; then
    clear_mark_rules "$mark" || return 1
  fi
  local err
  if ! err=$(wg-quick up "$name" 2>&1); then
    printf '%s\n' "$err" | grep -v '^\[#\]' | tail -3 | sed 's/^/    /' >&2
    return 1
  fi
  if [ -n "$mark" ] && ! ip rule show 2>/dev/null | grep -qE "lookup ${mark}( |$)"; then
    local ep ep_ip
    ep=$(get_field "$conf" "Endpoint"); ep_ip=${ep%:*}
    valid_ipv4 "$ep_ip" || ep_ip=""
    ip route add 0.0.0.0/0 dev "$name" table "$mark" 2>/dev/null || return 1
    ip rule add fwmark "$mark" table "$mark" 2>/dev/null || return 1
    if [ -n "$ep_ip" ]; then ip rule add to "$ep_ip" table main 2>/dev/null || true; fi
  fi
  if [ "$noenable" != "noenable" ]; then
    systemctl enable "wg-quick@$name" >/dev/null 2>&1 || return 1
  fi
  return 0
}

# ==================================================
# TUNNEL HELPERS (naming / key check / verify / xray)
# ==================================================
# clean_name: strip .conf, strip trailing _1 _2 ... suffixes, keep only
# [A-Za-z0-9_-], max 15 chars (kernel IFNAMSIZ).
clean_name() {
  local n="$1"
  n="${n%.conf}"
  while [[ "$n" =~ _[0-9]+$ ]]; do n="${n%_*}"; done
  n="${n//[^a-zA-Z0-9_-]/}"
  echo "${n:0:15}"
}

# key_in_use KEY: prints the name of an existing tunnel using the same PrivateKey
key_in_use() {
  local key="$1" skip="${2:-}" f n
  [ -z "$key" ] && return 1
  collect_tunnel_confs
  for f in "${TUNNEL_CONFS[@]}"; do
    n=$(basename "$f" .conf)
    [ -n "$skip" ] && [ "$n" = "$skip" ] && continue
    if [ "$(get_field "$f" "PrivateKey")" = "$key" ]; then printf '%s' "$n"; return 0; fi
  done
  return 1
}

# xray_outbound NAME MARK: outbound JSON for Xray
xray_outbound() {
  validate_name "$1" || return 1
  valid_mark "$2" || return 1
  local ds="UseIPv4"
  tunnel_has_v6 "$1" && ds="UseIP"
  cat << JSON
{
  "tag": "$1",
  "protocol": "freedom",
  "settings": { "domainStrategy": "$ds" },
  "streamSettings": {
    "sockopt": { "mark": $2 }
  }
}
JSON
}

# xray_rule_hint NAME: tell which routing.rules should point to this tag
xray_rule_hint() {
  local name="$1" f hit="" cfgs=(
    /usr/local/etc/xray/config.json /etc/xray/config.json /opt/xray/config.json
    /var/lib/pasarguard/xray_config.json /var/lib/marzban/xray_config.json
    /opt/pasarguard/xray_config.json /opt/marzban/xray_config.json )
  printf '%s\n' "${BLUE}Routing${NC}"
  echo ""
  for f in "${cfgs[@]}"; do
    [ -f "$f" ] || continue
    local m
    m=$(grep -nE "\"outboundTag\"[[:space:]]*:[[:space:]]*\"$name\"" "$f" 2>/dev/null | head -3)
    if [ -n "$m" ]; then
      hit=1
      printf '%s\n' "  ${GREEN}✓${NC} a routing rule already points to ${PINK}$name${NC} in ${GRAY}$f${NC}"
      echo "$m" | sed "s/^/    ${GRAY}line /;s/\$/${NC}/"
    fi
  done
  if [ -z "$hit" ]; then
    printf '%s\n' "  ${YELLOW}!${NC} No routing rule points to ${PINK}$name${NC} yet."
    printf '%s\n' "  ${GRAY}Add a rule to routing.rules (above any catch-all rule) with${NC}"
    printf '%s\n' "  ${GRAY}\"outboundTag\": \"$name\" and the inboundTag / user / domain${NC}"
    printf '%s\n' "  ${GRAY}that should leave through this tunnel, e.g.:${NC}"
    echo ""
    printf '%s\n' "${GRAY}  { \"type\": \"field\", \"inboundTag\": [\"YOUR-INBOUND\"], \"outboundTag\": \"$name\" }${NC}"
  fi
  echo ""
}

# verify_tunnel NAME MARK: handshake + policy routing + Mullvad exit check
verify_tunnel() {
  local name="$1" mark="$2" ts=0 i ping_pid="" hp="" mvf="" v6f="" rc=0
  validate_name "$name" || return 1
  valid_mark "$mark" || { printf '  %s✗ Bad table/mark: %s%s\n' "$RED" "$mark" "$NC"; return 1; }
  echo ""
  ( ping -I "$name" -c 3 -W 2 1.1.1.1 >/dev/null 2>&1 ) &
  ping_pid=$!
  ( for i in $(seq 1 24); do
      t=$(wg show "$name" latest-handshakes 2>/dev/null | awk 'NR==1{print $2}')
      [ -n "$t" ] && [ "$t" != "0" ] && exit 0
      sleep 0.5
    done; exit 1 ) &
  hp=$!
  if ! simple_wait "$hp" "Waiting for handshake..."; then
    kill "$hp" "$ping_pid" 2>/dev/null; wait "$hp" 2>/dev/null; wait "$ping_pid" 2>/dev/null
    printf '  %s✗ cancelled%s\n' "$YELLOW" "$NC"; return 1
  fi
  wait "$hp" 2>/dev/null
  kill "$ping_pid" 2>/dev/null; wait "$ping_pid" 2>/dev/null
  ts=$(get_handshake_ts "$name")
  if [ -z "$ts" ] || [ "$ts" = "0" ]; then
    printf '  %s✗ No handshake%s %s(check endpoint / keys)%s\n' "$RED" "$NC" "$GRAY" "$NC"
    rc=1
  else
    local now diff; now=$(date +%s); diff=$((now - ts)); [ "$diff" -lt 0 ] && diff=0
    if [ "$diff" -gt 180 ]; then
      printf '  %s! Stale handshake: %s ago%s\n' "$YELLOW" "$(hs_color "$ts")" "$NC"
      rc=1
    else
      printf '  %s✓%s Handshake: %s\n' "$GREEN" "$NC" "$(hs_full "$ts")"
    fi
  fi
  if ip rule show 2>/dev/null | grep -qE "lookup ${mark}( |$)" \
     && ip route show table "$mark" 2>/dev/null | grep -qE "(^| )dev ${name}( |$)"; then
    printf '  %s✓%s Policy route: %sfwmark%s %s%s%s %s→ table %s → %s%s\n' \
      "$GREEN" "$NC" "$GRAY" "$NC" "$PINK" "$mark" "$NC" "$GRAY" "$mark" "$name" "$NC"
  else
    printf '  %s✗ Policy route for mark %s is missing%s\n' "$RED" "$mark" "$NC"
    rc=1
  fi
  mvf=$(mktemp) || return 1
  ( curl -s --interface "$name" --max-time 10 https://am.i.mullvad.net/json > "$mvf" 2>/dev/null ) &
  local cpid=$!
  if ! simple_wait "$cpid" "Checking exit (am.i.mullvad.net)..."; then
    kill "$cpid" 2>/dev/null; wait "$cpid" 2>/dev/null; rm -f "$mvf"
    printf '  %s✗ cancelled%s\n' "$YELLOW" "$NC"; return 1
  fi
  wait "$cpid" 2>/dev/null
  local j mex city country ip
  j=$(cat "$mvf" 2>/dev/null); rm -f "$mvf"; mvf=""
  if [ -z "$j" ]; then
    printf '  %s✗ No response from am.i.mullvad.net%s\n' "$RED" "$NC"
    return 1
  fi
  mex=$(printf '%s' "$j" | grep -oE '"mullvad_exit_ip" *: *(true|false)' | grep -oE 'true|false')
  city=$(printf '%s' "$j" | grep -oE '"city" *: *"[^"]*"' | head -1 | sed -E 's/.*: *"(.*)"/\1/')
  country=$(printf '%s' "$j" | grep -oE '"country" *: *"[^"]*"' | head -1 | sed -E 's/.*: *"(.*)"/\1/')
  ip=$(printf '%s' "$j" | grep -oE '"ip" *: *"[^"]*"' | head -1 | sed -E 's/.*: *"(.*)"/\1/')
  if [ "$mex" = "true" ]; then
    printf '  %s✓%s mullvad_exit_ip: %strue%s\n' "$GREEN" "$NC" "$GREEN" "$NC"
  else
    printf '  %s✗ mullvad_exit_ip: %s%s\n' "$RED" "${mex:-unknown}" "$NC"
  fi
  printf '  %sExit:%s %s%s%s %s-%s %s%s, %s%s\n' "$GRAY" "$NC" "$LIGHT" "${ip:-?}" "$NC" \
    "$GRAY" "$NC" "$LIGHT" "${city:-?}" "${country:-?}" "$NC"
  if tunnel_has_v6 "$name"; then
    v6f=$(mktemp) || return $rc
    ( curl -6 -s --interface "$name" --max-time 8 https://am.i.mullvad.net/json > "$v6f" 2>/dev/null ) &
    cpid=$!
    if ! simple_wait "$cpid" "Checking IPv6..."; then
      kill "$cpid" 2>/dev/null; wait "$cpid" 2>/dev/null; rm -f "$v6f"
      printf '  %s✗ cancelled%s\n' "$YELLOW" "$NC"; return 1
    fi
    wait "$cpid" 2>/dev/null
    local v6ip
    v6ip=$(grep -oE '"ip" *: *"[^"]*"' "$v6f" | head -1 | sed -E 's/.*: *"(.*)"/\1/'); rm -f "$v6f"
    if [[ "$v6ip" == *:* ]]; then
      printf '  %s✓%s IPv6 works: %s%s%s\n' "$GREEN" "$NC" "$LIGHT" "$v6ip" "$NC"
    else
      printf '  %s!%s IPv6 is set up but no IPv6 answer came through this tunnel\n' "$YELLOW" "$NC"
    fi
  fi
  return $rc
}

# ==================================================
# UI HELPERS  (gradient / boxes / panels)
# ==================================================
rep() { local s; printf -v s '%*s' "$2" ''; printf '%s' "${s// /$1}"; }

# ==================================================
# SPINNER
# ==================================================
# simple_wait PID "label": one-line spinner while a command runs
simple_wait() {
  local pid="$1" label="$2" f=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏) i=0 intr=""
  if [ ! -t 1 ]; then wait "$pid" 2>/dev/null; return 0; fi
  _save_traps _SWTRAP
  trap 'intr=INT' INT
  trap 'intr=TERM' TERM
  trap 'intr=TSTP' TSTP
  trap 'term_guard_off' EXIT
  term_guard_on
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$intr" = "TSTP" ]; then
      intr=""
      term_guard_off
      trap - TSTP; kill -STOP $$ 2>/dev/null
      trap 'intr=TSTP' TSTP
      term_guard_on
      continue
    fi
    [ -n "$intr" ] && break
    printf '\r  %s%s%s  %s\033[K' "$PINK" "${f[$i]}" "$NC" "$label"
    sleep .08; i=$(( (i+1) % 10 ))
  done
  printf '\r\033[K'
  term_guard_off
  _restore_traps _SWTRAP
  if [ "$intr" = "INT" ]; then kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 130; fi
  if [ "$intr" = "TERM" ]; then kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 143; fi
  return 0
}

# ==================================================
# UI KIT
# ==================================================
ui_sep() {
  echo ""
  # blank line inside a recorded menu: keep it in the nav redraw
  if [ ${#NAV_ITEMS[@]} -gt 0 ]; then
    NAV_ITEMS+=($'\x1f\x1f\x1f0')
  fi
}
ui_line() { printf '  %s\n' "$1"; }
ui_title() {
  # Outbound submenu header: "-- Title -------" then gray subtitle.
  local _tw=$(( 51 - ${#1} - 5 )); [ "$_tw" -lt 3 ] && _tw=3
  [ "$COLS" -lt 53 ] && _tw=$(( COLS - ${#1} - 7 )); [ "$_tw" -lt 3 ] && _tw=3
  printf '  %s──%s %s%s%s %s%s%s\n' "$BLUE" "$NC" "$WHITE" "$1" "$NC" "$GRAY" "$(rep ─ $_tw)" "$NC"
  [ -n "$2" ] && printf '  %s%s%s\n' "$GRAY" "$2" "$NC"
  echo ""
}
# ui_item KEY LABEL [DESC] [KEYCOLOUR] [LABELCOLOUR]   (KEY may be empty = name only)
ui_item() {
  local k="$1" l="$2" d="$3" lc="${5:-$WHITE}" pl maxd kn
  nav_add "$k" "$l" "$d" "$([ "$lc" = "$RED" ] && echo 1 || echo 0)"
  # Outbound row: "  01 - Label          gray description"
  # number + dash blue-gray, label bold white (red: danger).
  local labw=${BP_LABW:-18}
  [ ${#l} -gt $labw ] && labw=${#l}
  printf -v pl "%-${labw}s" "$l"
  maxd=$(( COLS - 9 - labw - 2 )); [ "$maxd" -lt 0 ] && maxd=0
  d="${d:0:$maxd}"
  if [ -n "$k" ]; then
    if [[ "$k" =~ ^[0-9]+$ ]]; then printf -v kn '%02d' "$((10#$k))"; else printf -v kn '%2s' "$k"; fi
    if [ -n "$d" ]; then printf '  %s%s ─%s %s%s%s  %s%s%s\n' "${BLUEDIM:-$GRAY}" "$kn" "$NC" "$lc" "$pl" "$NC" "$GRAY" "$d" "$NC"
    else printf '  %s%s ─%s %s%s%s\n' "${BLUEDIM:-$GRAY}" "$kn" "$NC" "$lc" "$l" "$NC"; fi
  else printf '       %s%s%s  %s%s%s\n' "$lc" "$pl" "$NC" "$GRAY" "$d" "$NC"; fi
}
# ui_cmd KEY NAME [DESC] [KEYCOLOUR] [NAMECOLOUR] : a command row.
ui_cmd() {
  local k="$1" n="$2" d="$3" nc="${5:-$WHITE}"
  # labels are Title Case words, not lowercase commands
  local tn="${n//-/ }"; tn="${tn^}"
  ui_item "$k" "$tn" "$d" "" "$nc"
}

# ==================================================
# HEADER
# ==================================================
# compact header (all sub-screens)
header() {
  BP_LABW=18
  NAV_ITEMS=()
  clear
  printf '  %s▸%s %sOUTBOUND%s %s· %s%s\n' "$BLUE" "$NC" "$WHITE" "$NC" "$GRAY" "$OUTBOUND_VERSION" "$NC"
  echo ""
}

# main-menu header: OUTBOUND banner
header_full() {
  NAV_ITEMS=()
  clear
  # OUTBOUND banner: ANSI Shadow block letters, blue accent, 71 cols wide. Narrow terminals keep a
  # compact OUTBOUND wordmark so the menu still fits.
  local cols; cols=$(tput cols 2>/dev/null); [[ "$cols" =~ ^[0-9]+$ ]] || cols=$COLS
  echo ""
  if [ "$cols" -ge 74 ]; then
    printf '  %s%s%s\n' "$BLUE" ' ██████╗ ██╗   ██╗████████╗██████╗  ██████╗ ██╗   ██╗███╗   ██╗██████╗' "$NC"
    printf '  %s%s%s\n' "$BLUE" '██╔═══██╗██║   ██║╚══██╔══╝██╔══██╗██╔═══██╗██║   ██║████╗  ██║██╔══██╗' "$NC"
    printf '  %s%s%s\n' "$BLUE" '██║   ██║██║   ██║   ██║   ██████╔╝██║   ██║██║   ██║██╔██╗ ██║██║  ██║' "$NC"
    printf '  %s%s%s\n' "$BLUE" '██║   ██║██║   ██║   ██║   ██╔══██╗██║   ██║██║   ██║██║╚██╗██║██║  ██║' "$NC"
    printf '  %s%s%s\n' "$BLUE" '╚██████╔╝╚██████╔╝   ██║   ██████╔╝╚██████╔╝╚██████╔╝██║ ╚████║██████╔╝' "$NC"
    printf '  %s%s%s\n' "$BLUE" ' ╚═════╝  ╚═════╝    ╚═╝   ╚═════╝  ╚═════╝  ╚═════╝ ╚═╝  ╚═══╝╚═════╝' "$NC"
  else
    printf '  %s▸%s %sOUTBOUND%s\n' "$BLUE" "$NC" "$WHITE" "$NC"
  fi
  echo ""
  printf '  %sOutbound%s  %s%s%s\n' "$WHITE" "$NC" "$BLUE" "$OUTBOUND_VERSION" "$NC"
  printf '  %sTeleGram : none  |  GitHub : github.com/HiccupRYU/Outbound%s\n' "$GRAY" "$NC"
  local rw=71; [ "$cols" -lt 74 ] && rw=63; [ "$cols" -lt 65 ] && rw=$(( cols - 2 ))
  printf '  %s%s%s\n' "$GRAY" "$(rep ═ $rw)" "$NC"
  echo ""
  BP_LABW=18
}

# ==================================================
# 1) INSTALL
# ==================================================
_ensure_base_impl() {
  header
  ui_title "Base Install"
  local rc
  bg "Updating packages..." env DEBIAN_FRONTEND=noninteractive apt update -qq
  rc=$?
  [ $rc -eq 130 ] && { pause; return; }
  [ $rc -ne 0 ] && printf '%s\n' "  ${YELLOW}! apt update had warnings${NC}"
  bg "Installing WireGuard..." env DEBIAN_FRONTEND=noninteractive apt install -y wireguard wireguard-tools
  rc=$?
  [ $rc -eq 130 ] && { pause; return; }
  if [ $rc -ne 0 ] || ! command -v wg >/dev/null 2>&1; then
    printf '%s\n' "  ${RED}✗ WireGuard could not be installed${NC}"
    printf '%s\n' "  ${GRAY}Run: apt update && apt install -y wireguard wireguard-tools  (to see the error)${NC}"
    pause; return
  fi
  if ! mkdir -p "$WG_DIR"; then result_err "Could Not Create $WG_DIR."; pause; return; fi
  echo ""
  result_ok "WireGuard Installed."
  pause
}

# ==================================================
# 6) OPTIMIZE (BBR, congestion & sysctl tuning)
# ==================================================
# enable_bbr: fq qdisc + BBR congestion, persistent across reboots
_enable_bbr_impl() {
  header
  ui_title "Optimize"
  local rc=0
  modprobe tcp_bbr 2>/dev/null || rc=1
  mkdir -p /etc/modules-load.d /etc/sysctl.d || rc=1
  if [ $rc -eq 0 ] && ! grep -q '^tcp_bbr$' /etc/modules-load.d/modules.conf 2>/dev/null; then
    printf 'tcp_bbr\n' >> /etc/modules-load.d/modules.conf || rc=1
  fi
  if [ $rc -eq 0 ]; then
    cat > /etc/sysctl.d/99-bbr.conf << 'EOF' || rc=1
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
  fi
  if [ $rc -eq 0 ]; then sysctl --system >/dev/null 2>&1 || rc=1; fi
  echo ""
  if [ $rc -eq 0 ] && [ "$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)" = "bbr" ]; then
    result_ok "BBR Enabled."
  else
    result_err "BBR Failed."
  fi
  pause
}

# apply_sysctl_tuning: socket buffers, conntrack and backlog tuning
_apply_sysctl_tuning_impl() {
  header
  ui_title "Optimize"
  local rc=0
  mkdir -p /etc/sysctl.d || rc=1
  if [ $rc -eq 0 ]; then
    cat > /etc/sysctl.d/99-network-tuning.conf << 'EOF' || rc=1
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.core.rmem_max=26214400
net.core.wmem_max=26214400
net.ipv4.tcp_rmem=4096 87380 26214400
net.ipv4.tcp_wmem=4096 65536 26214400
net.netfilter.nf_conntrack_max=131072
net.core.somaxconn=4096
EOF
  fi
  modprobe tcp_bbr 2>/dev/null || rc=1
  if [ $rc -eq 0 ]; then sysctl --system >/dev/null 2>&1 || rc=1; fi
  echo ""
  if [ $rc -eq 0 ] && [ "$(sysctl -n net.core.rmem_max 2>/dev/null)" = "26214400" ]; then
    result_ok "Tuning Applied."
  else
    result_err "Tuning Failed."
  fi
  pause
}

# check_optimize: congestion/qdisc status + BBR availability
check_optimize() {
  header
  ui_title "Optimize"
  local cc qd avail
  cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo '?')
  qd=$(sysctl -n net.core.default_qdisc 2>/dev/null || echo '?')
  avail=$(sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null || echo '?')
  if [ "$cc" = "bbr" ]; then
    printf '%s\n' "  ${GREEN}✓${NC} Congestion: ${WHITE}bbr${NC} ${GRAY}(BBR active)${NC}"
  else
    printf '%s\n' "  ${YELLOW}!${NC} Congestion: ${WHITE}${cc}${NC} ${GRAY}(BBR not active - option 1 enables it)${NC}"
  fi
  printf '%s\n' "  ${GRAY}▸${NC} Qdisc: ${WHITE}${qd}${NC}  ${GRAY}available:${NC} ${WHITE}${avail}${NC}"
  pause
}

optimize_menu() {
  local choice cc qd rmem wmem buf
  while true; do
    header
    ui_title "Optimize"
    cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo '?')
    qd=$(sysctl -n net.core.default_qdisc 2>/dev/null || echo '?')
    rmem=$(sysctl -n net.core.rmem_max 2>/dev/null || echo '?')
    wmem=$(sysctl -n net.core.wmem_max 2>/dev/null || echo '?')
    buf='?'
    if [[ "$rmem" =~ ^[0-9]+$ ]] && [[ "$wmem" =~ ^[0-9]+$ ]]; then
      buf=$rmem; [ "$wmem" -gt "$buf" ] && buf=$wmem
    elif [[ "$rmem" =~ ^[0-9]+$ ]]; then buf=$rmem
    elif [[ "$wmem" =~ ^[0-9]+$ ]]; then buf=$wmem; fi
    stat_row "Congestion" "$cc"
    stat_row "Qdisc" "$qd"
    stat_row "Buffer max" "$buf"
    ui_sep
    ui_cmd 1 "BBR"    "Enable BBR (fq qdisc + BBR congestion)"
    ui_cmd 2 "tuning" "Apply sysctl tuning (buffers, conntrack, somaxconn)"
    ui_cmd 3 "check"  "Check congestion & qdisc status"
    echo ""
    read_choice choice 3 bbr tuning check
    case "$choice" in
      1|bbr) enable_bbr ;;
      2|tuning) apply_sysctl_tuning ;;
      3|check) check_optimize ;;
      0|"") return ;;
    esac
  done
}

# ==================================================
# 1) SETUP
# ==================================================
_add_tunnel_impl() {
  header
  ui_title "Setup"
  mkdir -p "$ADD_DIR" || { result_err "Could Not Create Upload Folder."; pause; return; }
  ui_line "${LIGHT}Upload your .conf file(s) to${NC}"
  ui_line "${PINK}$ADD_DIR/${NC}"
  ui_sep
  ui_line "${GRAY}scp file.conf root@SERVER:$ADD_DIR/${NC}"
  ui_line "${GRAY}or: nano $ADD_DIR/name.conf${NC}"
  echo ""
  local ans=""
  prompt_read ans "$(menu_prompt)" || return
  [ "$ans" = "0" ] && return
  local -a confs=("$ADD_DIR"/*.conf)
  if [ "${#confs[@]}" -eq 0 ]; then
    echo ""
    printf '  %sNo .conf file found in %s%s\n' "$RED" "$ADD_DIR" "$NC"
    pause; return
  fi
  local src="" count="${#confs[@]}"
  if [ "$count" -gt 1 ]; then
    echo ""
    local i=1 c sel=""
    local -a files=()
    for c in "${confs[@]}"; do
      files[$i]="$c"
      ui_item "$i" "$(basename "$c")"
      i=$((i+1))
    done
    ui_sep
    ui_cmd a "import" "Import every file" "$YELLOW"
    ui_cmd b "best"   "Pick the lowest ping, then add it" "$GREEN"
    echo ""
    read_choice sel "$count" a A all import b B best
    case "$sel" in
      0|"") return ;;
      a|A|all|import) import_folder noprompt; return ;;
      b|B|best)
        BEST_FILE=""
        auto_pick_best
        if [ -z "$BEST_FILE" ]; then pause; return; fi
        echo ""
        prompt_read ans "${WHITE}Add $(basename "$BEST_FILE" .conf) now?${NC} (Y/n): " || return
        [[ "$ans" =~ ^[Nn]$ ]] && return
        src="$BEST_FILE" ;;
      *)
        if [[ "$sel" =~ ^[0-9]+$ ]] && [ -n "${files[$sel]:-}" ]; then src="${files[$sel]}"
        else invalid_choice "$count"; pause; return; fi ;;
    esac
  else
    src="${confs[0]}"
  fi
  local base name=""
  base=$(clean_name "$(basename "$src")")
  echo ""
  printf '  %sSelected:%s %s%s%s\n' "$BLUE" "$NC" "$PINK" "$(basename "$src")" "$NC"
  echo ""
  prompt_read name "${WHITE}Interface name${NC} [$base]: " || return
  [ -z "$name" ] && name="$base"
  while true; do
    if ! validate_name "$name"; then
      printf '  %sInvalid name: letters, numbers, - and _ only, max 15 chars%s\n' "$RED" "$NC"
      prompt_read name "  ${WHITE}Another name${NC} (empty = cancel): " || return
      [ -z "$name" ] && return
      continue
    fi
    if [ -f "$WG_DIR/$name.conf" ]; then
      printf '  %s! %s already exists - it will NOT be overwritten%s\n' "$YELLOW" "$name" "$NC"
      prompt_read name "  ${WHITE}Another name${NC} (empty = cancel): " || return
      [ -z "$name" ] && return
      continue
    fi
    break
  done
  local pk dup
  pk=$(get_field "$src" "PrivateKey")
  dup=$(key_in_use "$pk")
  if [ -n "$dup" ]; then
    echo ""
    printf '  %s✗ This PrivateKey is already used by tunnel %s%s%s on this server.%s\n' "$RED" "$PINK" "$dup" "$RED" "$NC"
    printf '  %sOne key must not be active on two tunnels/servers at once. Stopped.%s\n' "$GRAY" "$NC"
    pause; return
  fi
  local mark
  mark=$(find_free_table)
  if ! valid_mark "$mark"; then
    printf '  %sNo free table available%s\n' "$RED" "$NC"
    pause; return
  fi
  printf '  %sTable / mark:%s %s%s%s %s(first free)%s\n' "$GRAY" "$NC" "$PINK" "$mark" "$NC" "$GRAY" "$NC"
  if ! make_config "$name" "$src" "$mark"; then
    printf '  %sInvalid config file%s\n' "$RED" "$NC"
    rm -f "$WG_DIR/$name.conf"
    pause; return
  fi
  echo ""
  printf '  %s▶%s Bringing up %s%s%s...\n' "$GREEN" "$NC" "$PINK" "$name" "$NC"
  if ! bring_up "$name"; then
    result_err "$name Failed To Start."
    rm -f "$WG_DIR/$name.conf"
    clear_mark_rules "$mark"
    pause; return
  fi
  result_ok "$name Started."
  verify_tunnel "$name" "$mark"
  echo ""
  printf '%sXray outbound%s\n' "$BLUE" "$NC"
  echo ""
  xray_outbound "$name" "$mark"
  echo ""
  xray_rule_hint "$name"
  rm -f "$src" 2>/dev/null
  pause
}

# ==================================================
# OUTBOUNDS
# ==================================================
show_outbounds() {
  header
  ui_title "Outbounds"
  ui_cmd 1 "all"    "All tunnels (single array)" "$GREEN"
  ui_cmd 2 "single" "One tunnel" "$GREEN"
  echo ""
  local ch=""
  read_choice ch 2 all single
  [[ -z "$ch" || "$ch" = "0" ]] && return
  collect_tunnel_confs
  if [ "${#TUNNEL_CONFS[@]}" -eq 0 ]; then
    printf '  %sNo tunnels%s\n' "$RED" "$NC"; pause; return
  fi
  case "$ch" in
    1|all)
      echo ""; echo "["
      local first=1 conf name mark
      for conf in "${TUNNEL_CONFS[@]}"; do
        name=$(basename "$conf" .conf)
        mark=$(get_mark "$conf")
        if ! valid_mark "$mark"; then
          printf '  %s! skipping %s: no valid table/mark%s\n' "$YELLOW" "$name" "$NC" >&2
          continue
        fi
        [ $first -eq 0 ] && echo ","
        first=0
        xray_outbound "$name" "$mark" | sed 's/^/  /'
      done
      echo ""; echo "]"
      ;;
    2|single)
      local i=1 conf sel=""
      local -a names=()
      echo ""
      for conf in "${TUNNEL_CONFS[@]}"; do
        local name; name=$(basename "$conf" .conf)
        names[$i]="$name"
        ui_item "$i" "$name"
        i=$((i+1))
      done
      echo ""
      read_choice sel "$((i-1))"
      [[ -z "$sel" || "$sel" = "0" ]] && return
      local name="${names[$sel]:-}"
      [ -z "$name" ] && { invalid_choice "$((i-1))"; pause; return; }
      local mark; mark=$(get_mark "$WG_DIR/$name.conf")
      if ! valid_mark "$mark"; then
        printf '  %s! %s has no valid table/mark%s\n' "$YELLOW" "$name" "$NC"; pause; return
      fi
      echo ""
      xray_outbound "$name" "$mark"
      ;;
  esac
  pause
}

# ==================================================
# 7) TOGGLE
# ==================================================

# ==================================================
# 8) HEALTH
# ==================================================

# ==================================================
# 9) BEST
# ==================================================
_auto_pick_best_impl() {
  header
  ui_title "Auto-pick Best"
  mkdir -p "$IMPORT_DIR" || { pause; return; }
  local -a confs=("$IMPORT_DIR"/*.conf)
  if [ "${#confs[@]}" -eq 0 ]; then
    printf '  %sNo .conf files in %s%s\n' "$RED" "$IMPORT_DIR" "$NC"
    echo ""
    printf '%sUpload configs to:%s\n' "$GRAY" "$NC"
    printf '%s%s/%s\n' "$GRAY" "$IMPORT_DIR" "$NC"
    pause; return
  fi
  printf "  ${BLUE}%-${W_BEST}s%-${W_PING}s%-10s%s${NC}\n" "FILE" "PING" "LOSS" "STATUS"
  echo ""
  declare -A results=()
  local -A result_files=()
  local conf
  # wgtest is always cleaned up, even on interrupt/exit
  trap 'cleanup_wgtest' EXIT
  for conf in "${confs[@]}"; do
    local name; name=$(basename "$conf" .conf)
    cleanup_wgtest
    if ! make_test_config "wgtest" "$conf" "$TEST_TABLE" 2>/dev/null; then
      printf "  ${PINK}%-${W_BEST}s${NC}${RED}%-${W_PING}s%-10s%s${NC}\n" "$name" "--" "--" "BAD"
      continue
    fi
    if ! wg-quick up wgtest 2>/dev/null; then
      printf "  ${PINK}%-${W_BEST}s${NC}${RED}%-${W_PING}s%-10s%s${NC}\n" "$name" "--" "--" "UP-FAIL"
      cleanup_wgtest
      continue
    fi
    sleep 3
    local hs; hs=$(get_handshake_ts wgtest)
    if [ -z "$hs" ] || [ "$hs" = "0" ]; then
      printf "  ${PINK}%-${W_BEST}s${NC}${RED}%-${W_PING}s%-10s%s${NC}\n" "$name" "--" "--" "NO-HS"
    else
      local result loss avg
      result=$(ping -c 5 -W 2 -I wgtest 1.1.1.1 2>/dev/null)
      loss=$(printf '%s' "$result" | grep -oP '\d+(?=% packet loss)')
      avg=$(printf '%s' "$result" | grep -oP 'rtt.*= \K[0-9.]+(?=/)')
      if [ -z "$avg" ]; then
        printf "  ${PINK}%-${W_BEST}s${NC}${RED}%-${W_PING}s%-10s%s${NC}\n" "$name" "--" "${loss:-100}%" "FAIL"
      else
        local pc; pc=$(ping_color "$avg")
        printf "  ${PINK}%-${W_BEST}s${NC}${pc}%-${W_PING}s${NC}${WHITE}%-10s${NC}${GREEN}%s${NC}\n" "$name" "${avg}ms" "${loss}%" "OK"
        results["$name"]="$avg"
        result_files["$name"]="$conf"
      fi
    fi
    cleanup_wgtest
    sleep 1
  done
  trap - EXIT
  cleanup_wgtest
  echo ""
  local best="" best_ping=999999 name
  for name in "${!results[@]}"; do
    local p="${results[$name]}"
    if awk -v a="$p" -v b="$best_ping" 'BEGIN{exit !(a<b)}'; then
      best="$name"; best_ping="$p"
    fi
  done
  if [ -n "$best" ]; then
    printf '  %sBest:%s %s%s%s %s(%sms)%s\n' "$GREEN" "$NC" "$PINK" "$best" "$NC" "$GRAY" "$best_ping" "$NC"
    BEST_FILE="${result_files[$best]}"
  else
    printf '  %sNo working config%s\n' "$RED" "$NC"
    BEST_FILE=""
  fi
}

# ==================================================
# 10) IMPORT
# ==================================================
_import_folder_impl() {
  header
  ui_title "Import Folder"
  mkdir -p "$IMPORT_DIR" || { pause; return; }
  local ans=""
  if [ "${1:-}" != "noprompt" ]; then
    printf '%sUpload .conf files to:%s\n' "$BLUE" "$NC"
    printf '  %s%s/%s\n' "$PINK" "$IMPORT_DIR" "$NC"
    echo ""
    printf '%sFrom your PC:%s\n' "$GRAY" "$NC"
    printf '%s  scp *.conf root@SERVER:%s/%s\n' "$GRAY" "$IMPORT_DIR" "$NC"
    echo ""
    prompt_read ans "${WHITE}▶ Press Enter after upload...${NC}" || return
  fi
  local -a confs=("$IMPORT_DIR"/*.conf)
  if [ "${#confs[@]}" -eq 0 ]; then
    echo ""
    printf '  %sNo .conf files in %s%s\n' "$RED" "$IMPORT_DIR" "$NC"
    pause; return
  fi
  echo ""
  printf '%sFound:%s\n' "$BLUE" "$NC"
  local c
  for c in "${confs[@]}"; do printf '  %s%s%s\n' "$PINK" "$(basename "$c")" "$NC"; done
  echo ""
  if [ "${1:-}" != "noprompt" ]; then
    prompt_read ans "${WHITE}Import all?${NC} (y/N): " || return
    [[ "$ans" =~ ^[Yy]$ ]] || return
  fi
  echo ""
  printf '  %sTables are assigned automatically (first free).%s\n' "$GRAY" "$NC"
  echo ""
  local count=0 skipped=0 conf
  for conf in "${confs[@]}"; do
    [ -f "$conf" ] || continue
    local base name=""
    base=$(clean_name "$(basename "$conf")")
    if ! prompt_read name "  Name for $(basename "$conf") [$base]: "; then
      printf '  %sImport aborted (EOF).%s\n' "$YELLOW" "$NC"; pause; return
    fi
    [ -z "$name" ] && name="$base"
    if ! validate_name "$name"; then
      printf '  %sskip %s (invalid name: letters/numbers/-/_ only, max 15 chars)%s\n' "$RED" "$name" "$NC"
      skipped=$((skipped+1)); continue
    fi
    if [ -f "$WG_DIR/$name.conf" ]; then
      printf '  %s! %s already exists - not overwritten%s\n' "$YELLOW" "$name" "$NC"
      if ! prompt_read name "  Another name (empty = skip): "; then
        printf '  %sImport aborted (EOF).%s\n' "$YELLOW" "$NC"; pause; return
      fi
      if [ -z "$name" ] || ! validate_name "$name" || [ -f "$WG_DIR/$name.conf" ]; then
        printf '  %sskip %s%s\n' "$YELLOW" "$base" "$NC"
        skipped=$((skipped+1)); continue
      fi
    fi
    local pk dup
    pk=$(get_field "$conf" "PrivateKey")
    dup=$(key_in_use "$pk")
    if [ -n "$dup" ]; then
      printf '  %s✗ skip %s: PrivateKey already used by %s%s%s\n' "$RED" "$name" "$PINK" "$dup" "$NC"
      skipped=$((skipped+1)); continue
    fi
    local mark; mark=$(find_free_table)
    if ! valid_mark "$mark"; then
      printf '  %sskip %s (no free table)%s\n' "$RED" "$name" "$NC"
      skipped=$((skipped+1)); continue
    fi
    if ip rule show 2>/dev/null | grep -qE "lookup ${mark}( |$)"; then
      printf '    %s! table %s in use, skipping%s\n' "$YELLOW" "$mark" "$NC"
      skipped=$((skipped+1)); continue
    fi
    if ! make_config "$name" "$conf" "$mark"; then
      printf '    %sskip %s (invalid)%s\n' "$RED" "$name" "$NC"
      rm -f "$WG_DIR/$name.conf"
      skipped=$((skipped+1)); continue
    fi
    if ! bring_up "$name"; then
      printf '    %s✗ %s failed to bring up%s\n' "$RED" "$name" "$NC"
      rm -f "$WG_DIR/$name.conf"
      clear_mark_rules "$mark"
      skipped=$((skipped+1)); continue
    fi
    if ! ip rule show 2>/dev/null | grep -qE "lookup ${mark}( |$)"; then
      printf '    %s✗ %s: routing rule missing - removed again%s\n' "$RED" "$name" "$NC"
      wg-quick down "$name" >/dev/null 2>&1
      systemctl disable "wg-quick@$name" >/dev/null 2>&1
      rm -f "$WG_DIR/$name.conf"
      clear_mark_rules "$mark"
      skipped=$((skipped+1)); continue
    fi
    printf '  %s✓%s %s%s%s  %s(table %s)%s\n' "$GREEN" "$NC" "$PINK" "$name" "$NC" "$GRAY" "$mark" "$NC"
    verify_tunnel "$name" "$mark"
    echo ""
    xray_outbound "$name" "$mark"
    echo ""
    xray_rule_hint "$name"
    count=$((count+1))
  done
  echo ""
  printf '  %sImported:%s %s%s%s\n' "$GREEN" "$NC" "$WHITE" "$count" "$NC"
  [ "$skipped" -gt 0 ] && printf '  %sSkipped:%s %s%s%s\n' "$YELLOW" "$NC" "$WHITE" "$skipped" "$NC"
  pause
}

# ==================================================
# 11) RENAME
# ==================================================
_rename_tunnel_impl() {
  local old="$1" new=""
  [ -z "$old" ] && return
  validate_name "$old" || return
  echo ""
  prompt_read new "${WHITE}New name${NC}: " || return
  [ -z "$new" ] && return
  if ! validate_name "$new"; then
    printf '  %sInvalid name: letters, numbers, - and _ only, max 15 chars%s\n' "$RED" "$NC"
    pause; return
  fi
  if [ -e "$WG_DIR/$new.conf" ]; then
    printf '  %sExists%s\n' "$RED" "$NC"; pause; return
  fi
  tunnel_state "$old"
  local was_up="$TS_UP" was_en="$TS_ENABLED"
  if [ "$was_up" = "1" ]; then
    wg-quick down "$old" >/dev/null 2>&1 || { result_err "Rename Failed (could not stop $old)."; pause; return; }
  fi
  if ! mv "$WG_DIR/$old.conf" "$WG_DIR/$new.conf"; then
    result_err "Rename Failed."
    restore_tunnel_state "$old" "$was_up" "$was_en"
    pause; return
  fi
  chmod 600 "$WG_DIR/$new.conf" || true
  systemctl disable "wg-quick@$old" >/dev/null 2>&1 || true
  if ! restore_tunnel_state "$new" "$was_up" "$was_en"; then
    result_err "Renamed, But $new Failed To Start."
    LAST_RENAMED="$new"
    pause; return
  fi
  LAST_RENAMED="$new"
  result_ok "Tunnel Renamed."
  printf '  %s! Update outbound tag in panel%s\n' "$YELLOW" "$NC"
  pause
}

# ==================================================
# 12) REPLACE
# ==================================================
_replace_tunnel_impl() {
  header
  ui_title "Replace Tunnel"
  local name="$1"
  [ -z "$name" ] && return
  validate_name "$name" || return
  local old_conf="$WG_DIR/$name.conf" old_mark old_ep
  old_mark=$(get_mark "$old_conf")
  old_ep=$(get_field "$old_conf" "Endpoint")
  if ! valid_mark "$old_mark"; then
    printf '  %s✗ %s has no valid table/mark - fix or migrate it first%s\n' "$RED" "$name" "$NC"
    pause; return
  fi
  mkdir -p "$REPLACE_DIR" || { pause; return; }
  printf '  %stunnel    %s%s%s%s\n' "$GRAY" "$NC" "$PINK" "$name" "$NC"
  printf '  %sendpoint  %s%s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$old_ep" "$NC"
  printf '  %stable     %s%s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$old_mark" "$NC"
  ui_sep
  ui_line "${LIGHT}Upload the NEW .conf to${NC}"
  ui_line "${PINK}$REPLACE_DIR/${NC}"
  ui_line "${GRAY}scp newfile.conf root@SERVER:$REPLACE_DIR/${NC}"
  echo ""
  local ans=""
  prompt_read ans "$(menu_prompt)" || return
  [ "$ans" = "0" ] && return
  local -a news=("$REPLACE_DIR"/*.conf)
  if [ "${#news[@]}" -eq 0 ]; then
    echo ""
    printf '  %sNo .conf file found in %s%s\n' "$RED" "$REPLACE_DIR" "$NC"
    pause; return
  fi
  local src="" count="${#news[@]}"
  if [ "$count" -gt 1 ]; then
    echo ""
    local j=1 c fsel=""
    local -a files=()
    for c in "${news[@]}"; do
      files[$j]="$c"
      ui_item "$j" "$(basename "$c")"
      j=$((j+1))
    done
    echo ""
    read_choice fsel "$((j-1))"
    [[ -z "$fsel" || "$fsel" = "0" ]] && return
    src="${files[$fsel]:-}"
    if [ -z "$src" ]; then invalid_choice "$((j-1))"; pause; return; fi
  else
    src="${news[0]}"
  fi
  echo ""
  printf '  %sNew file:%s %s%s%s\n' "$BLUE" "$NC" "$PINK" "$(basename "$src")" "$NC"
  if ! parse_config "$src"; then
    printf '  %sInvalid new config file%s\n' "$RED" "$NC"
    pause; return
  fi
  printf '  %snew endpoint: %s%s\n' "$GRAY" "$PC_endpoint" "$NC"
  printf '  %snew pubkey:   %s...%s\n' "$GRAY" "${PC_pubkey:0:20}" "$NC"
  echo ""
  local dupk; dupk=$(key_in_use "$PC_privkey" "$name")
  if [ -n "$dupk" ]; then
    printf '  %s✗ This PrivateKey is already used by tunnel %s%s%s on this server.%s\n' "$RED" "$PINK" "$dupk" "$RED" "$NC"
    printf '  %sOne key must not be active on two tunnels/servers at once. Stopped.%s\n' "$GRAY" "$NC"
    pause; return
  fi
  prompt_read ans "${YELLOW}Replace $name?${NC} (y/N): " || return
  [[ "$ans" =~ ^[Yy]$ ]] || return
  tunnel_state "$name"
  local was_up="$TS_UP" was_en="$TS_ENABLED"
  local bak
  bak=$(unique_file /root "wg-replace-backup-$name-" ".conf") || { result_err "Backup Failed. Replace stopped."; pause; return; }
  if ! cp "$old_conf" "$bak" || ! chmod 600 "$bak" || ! cmp -s "$old_conf" "$bak"; then
    rm -f "$bak"
    result_err "Backup Failed. Replace stopped."
    pause; return
  fi
  printf '  %sBackup: %s%s\n' "$GRAY" "$bak" "$NC"
  if [ "$was_up" = "1" ]; then
    printf '  %s▶ Down old tunnel...%s\n' "$YELLOW" "$NC"
    wg-quick down "$name" >/dev/null 2>&1 || { result_err "Could Not Stop $name."; pause; return; }
  fi
  if ! make_config "$name" "$src" "$old_mark" 2>/dev/null; then
    printf '  %sFailed. Restoring backup...%s\n' "$RED" "$NC"
    if cp "$bak" "$old_conf" && chmod 600 "$old_conf"; then
      restore_tunnel_state "$name" "$was_up" "$was_en" || result_err "Backup Restored But Tunnel Failed To Start."
    else
      result_err "Restore Of Backup Failed. Backup kept: $bak"
    fi
    pause; return
  fi
  if [ "$was_up" != "1" ]; then
    # preserve prior state: a down/disabled tunnel stays down/disabled
    restore_tunnel_state "$name" 0 "$was_en" || true
    result_ok "Replace Complete (tunnel stays down)."
    rm -f "$src" 2>/dev/null
    pause; return
  fi
  printf '  %s▶ Up with new config...%s\n' "$YELLOW" "$NC"
  if ! restore_tunnel_state "$name" 1 "$was_en"; then
    printf '  %s✗ New tunnel failed to start%s\n' "$RED" "$NC"
    prompt_read ans "${YELLOW}Restore backup?${NC} (y/N): " || { pause; return; }
    if [[ "$ans" =~ ^[Yy]$ ]]; then
      wg-quick down "$name" >/dev/null 2>&1
      if cp "$bak" "$old_conf" && chmod 600 "$old_conf" && restore_tunnel_state "$name" "$was_up" "$was_en"; then
        result_ok "Backup Restored."
      else
        result_err "Backup Restore Failed. Backup kept: $bak"
      fi
    fi
    pause; return
  fi
  sleep 3
  echo ""
  local result tmpc; tmpc=$(mktemp) || { pause; return; }
  ( curl -s --interface "$name" --max-time 8 https://ipinfo.io > "$tmpc" 2>/dev/null ) &
  local cpid=$!
  if ! simple_wait "$cpid" "Checking connectivity..."; then
    kill "$cpid" 2>/dev/null; wait "$cpid" 2>/dev/null; rm -f "$tmpc"
    printf '  %s✗ cancelled%s\n' "$YELLOW" "$NC"; pause; return
  fi
  wait "$cpid" 2>/dev/null
  result=$(cat "$tmpc" 2>/dev/null); rm -f "$tmpc"
  if [ -n "$result" ]; then
    local rip rcity rcc
    rip=$(printf '%s' "$result" | grep -oE '"ip": *"[^"]*"' | head -1 | sed -E 's/.*: *"(.*)"/\1/')
    rcity=$(printf '%s' "$result" | grep -oE '"city": *"[^"]*"' | head -1 | sed -E 's/.*: *"(.*)"/\1/')
    rcc=$(printf '%s' "$result" | grep -oE '"country": *"[^"]*"' | head -1 | sed -E 's/.*: *"(.*)"/\1/')
    result_ok "Replace Complete."
    printf '    %sExit:%s %s%s%s %s-%s %s%s, %s%s\n' "$GRAY" "$NC" "$LIGHT" "${rip:-?}" "$NC" \
      "$GRAY" "$NC" "$LIGHT" "${rcity:-?}" "${rcc:-?}" "$NC"
  else
    printf '  %s✗ New tunnel not responding%s\n' "$RED" "$NC"
    echo ""
    local restore_ans=""
    prompt_read restore_ans "${YELLOW}Restore backup?${NC} (y/N): " || { pause; return; }
    if [[ "$restore_ans" =~ ^[Yy]$ ]]; then
      wg-quick down "$name" >/dev/null 2>&1
      if cp "$bak" "$old_conf" && chmod 600 "$old_conf" && restore_tunnel_state "$name" "$was_up" "$was_en"; then
        result_ok "Backup Restored."
      else
        result_err "Backup Restore Failed. Backup kept: $bak"
      fi
    fi
  fi
  rm -f "$src" 2>/dev/null
  pause
}

# ==================================================
# 13) WATCHDOG
# ==================================================
watchdog_installed() {
  [ -f /etc/systemd/system/wg-watchdog.timer ] || [ -x /usr/local/bin/wg-watchdog.sh ]
}

watchdog_menu() {
  header
  if systemctl is-active --quiet wg-watchdog.timer 2>/dev/null; then
    ui_title "Watchdog" "Running — Auto-Reconnects Stale Tunnels"
    ui_item 1 "Status"    "timer status"
    ui_item 2 "Logs"      "last watchdog actions"
    ui_item 3 "Uninstall" "remove the watchdog" "$RED" "$RED"
    echo ""
    local w
    read_choice w 3 status logs uninstall
    case $w in
      0|"") ;;
      1|status) header; systemctl status wg-watchdog.timer --no-pager; pause;;
      2|logs) header; tail -50 /var/log/wg-watchdog.log 2>/dev/null; pause;;
      3|uninstall) uninstall_watchdog ;;
    esac
  elif watchdog_installed; then
    ui_title "Watchdog" "Stopped — Installed But Not Running"
    ui_item 1 "Status"    "timer status"
    ui_item 2 "Logs"      "last watchdog actions"
    ui_item 3 "Start"     "start the watchdog timer"
    ui_item 4 "Uninstall" "remove the watchdog" "$RED" "$RED"
    echo ""
    local w
    read_choice w 4 status logs start uninstall
    case $w in
      0|"") ;;
      1|status) header; systemctl status wg-watchdog.timer --no-pager; pause;;
      2|logs) header; tail -50 /var/log/wg-watchdog.log 2>/dev/null; pause;;
      3|start)
        systemctl enable --now wg-watchdog.timer >/dev/null 2>&1
        systemctl start wg-watchdog.service >/dev/null 2>&1
        if systemctl is-active --quiet wg-watchdog.timer 2>/dev/null; then
          result_ok "Watchdog Started."
        else
          result_err "Watchdog Failed To Start."
        fi
        pause ;;
      4|uninstall) uninstall_watchdog ;;
    esac
  else
    ui_title "Watchdog" "Off — Stale Tunnels Stay Down"
    ui_item 1 "Install" "auto-reconnect stale tunnels every 30s"
    echo ""
    local w
    read_choice w 1 install
    case $w in
      1|install) install_watchdog ;;
      0|"") ;;
    esac
  fi
}

_install_watchdog_impl() {
  header
  ui_title "Watchdog Install"
  local rc=0

  cat > /usr/local/bin/wg-watchdog.sh << 'WD_EOF' || rc=1
#!/bin/bash
WG_DIR="/etc/wireguard"
STALE=180
LOG="/var/log/wg-watchdog.log"
shopt -s nullglob
# never race a mutating CLI operation (same lock file)
exec 9>>"$WG_DIR/.wgm.lock" 2>/dev/null && flock -n 9 || exit 0
log() { echo "$(date +'%F %T') $*" >> "$LOG"; }
# keep the log small (a tunnel that cannot come up would otherwise fill it)
if [ -f "$LOG" ] && [ "$(stat -c %s "$LOG" 2>/dev/null || echo 0)" -gt 1048576 ]; then
  tail -n 500 "$LOG" > "$LOG.tmp" && mv -f "$LOG.tmp" "$LOG"
fi

for conf in "$WG_DIR"/*.conf; do
  [ -f "$conf" ] || continue
  name=$(basename "$conf" .conf)
  [ "$name" = "wgtest" ] && continue
  [[ "$name" =~ ^[a-zA-Z0-9_-]+$ ]] && [ "${#name}" -le 15 ] || continue
  # a tunnel switched off on purpose (disabled) must stay down
  systemctl is-enabled --quiet "wg-quick@$name" 2>/dev/null || continue
  if ! ip link show "$name" >/dev/null 2>&1; then
    log "DOWN: $name - bringing up"
    wg-quick up "$name" 2>&1 | tee -a "$LOG"
    continue
  fi
  ts=$(wg show "$name" latest-handshakes 2>/dev/null | awk '{print $2}')
  if [ -z "$ts" ] || [ "$ts" = "0" ]; then
    log "STALE: $name - no handshake, restarting"
    wg-quick down "$name" 2>/dev/null
    sleep 2
    wg-quick up "$name" 2>&1 | tee -a "$LOG"
    continue
  fi
  now=$(date +%s)
  diff=$(( now - ts )); [ "$diff" -lt 0 ] && diff=0
  if [ $diff -gt $STALE ]; then
    log "STALE: $name - handshake ${diff}s old, restarting"
    wg-quick down "$name" 2>/dev/null
    sleep 2
    wg-quick up "$name" 2>&1 | tee -a "$LOG"
  fi
done
WD_EOF
  [ $rc -eq 0 ] && { chmod +x /usr/local/bin/wg-watchdog.sh || rc=1; }

  [ $rc -eq 0 ] && cat > /etc/systemd/system/wg-watchdog.service << 'SVC_EOF' || rc=1
[Unit]
Description=WireGuard Watchdog
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/local/bin/wg-watchdog.sh
SVC_EOF

  [ $rc -eq 0 ] && cat > /etc/systemd/system/wg-watchdog.timer << 'TMR_EOF' || rc=1
[Unit]
Description=Run WG Watchdog every 30s
[Timer]
OnBootSec=60
OnUnitActiveSec=30
[Install]
WantedBy=timers.target
TMR_EOF

  if [ $rc -eq 0 ]; then systemctl daemon-reload >/dev/null 2>&1 || rc=1; fi
  if [ $rc -eq 0 ]; then systemctl enable --now wg-watchdog.timer >/dev/null 2>&1 || rc=1; fi
  if [ $rc -eq 0 ]; then systemctl start wg-watchdog.service >/dev/null 2>&1 || rc=1; fi
  if [ $rc -ne 0 ] || ! systemctl is-active --quiet wg-watchdog.timer 2>/dev/null; then
    result_err "Watchdog Install Failed."
    pause; return
  fi
  result_ok "Watchdog Installed."
  printf '%s\n' "  ${GRAY}Log: /var/log/wg-watchdog.log${NC}"
  pause
}

_uninstall_watchdog_impl() {
  local rc=0
  systemctl disable --now wg-watchdog.timer >/dev/null 2>&1 || true
  rm -f /etc/systemd/system/wg-watchdog.service || rc=1
  rm -f /etc/systemd/system/wg-watchdog.timer || rc=1
  rm -f /usr/local/bin/wg-watchdog.sh || rc=1
  systemctl daemon-reload >/dev/null 2>&1 || rc=1
  if [ $rc -eq 0 ]; then result_ok "Watchdog Removed."; else result_err "Watchdog Removal Incomplete."; fi
  pause
}

# ==================================================
# 14) LOGS
# ==================================================
view_logs() {
  local name="$1"
  [ -z "$name" ] && return
  clear
  journalctl -u "wg-quick@$name" -n 100 --no-pager
  echo ""
  pause
}

# ==================================================
# 16) BACKUP & RESTORE
# ==================================================

# ==================================================
# FULL-STATE BACKUP / RESTORE ENGINE
# Archive layout (allowlist only on restore):
#   wireguard/<name>.conf            tunnel configs
#   wireguard/.wgm-panel.json        panel settings (path/code hash/port)
#   wireguard/.wgm-panel-cert.pem / -key.pem / -history.db / -audit.log
#   wireguard/.outbound-update.conf  update repository
#   watchdog/wg-watchdog.sh|.service|.timer
#   sysctl/99-bbr.conf / 99-network-tuning.conf
#   manifest/enabled.txt / up.txt    prior up/enabled state
# Legacy flat archives (just *.conf, flat panel files) also restore.
# ==================================================
STATE_MAX_ENTRIES=500
STATE_MAX_FILE=$((32*1024*1024))
STATE_MAX_TOTAL=$((128*1024*1024))
STATE_MAX_ARCHIVE=$((64*1024*1024))

# state_rel_dest REL: print "DEST MODE" for an allowlisted archive
# path, or nothing when the path is not allowed.
state_rel_dest() {
  local rel="$1" base
  case "$rel" in
    wireguard/.wgm-panel.json|.wgm-panel.json)
      printf '%s 600' "$WG_DIR/.wgm-panel.json" ;;
    wireguard/.wgm-panel-cert.pem|.wgm-panel-cert.pem)
      printf '%s 600' "$WG_DIR/.wgm-panel-cert.pem" ;;
    wireguard/.wgm-panel-key.pem|.wgm-panel-key.pem)
      printf '%s 600' "$WG_DIR/.wgm-panel-key.pem" ;;
    wireguard/.wgm-panel-history.db|.wgm-panel-history.db)
      printf '%s 600' "$WG_DIR/.wgm-panel-history.db" ;;
    wireguard/.wgm-panel-audit.log|.wgm-panel-audit.log)
      printf '%s 600' "$WG_DIR/.wgm-panel-audit.log" ;;
    wireguard/.outbound-update.conf|.outbound-update.conf)
      printf '%s 600' "$WG_DIR/.outbound-update.conf" ;;
    watchdog/wg-watchdog.sh) printf '%s 755' "/usr/local/bin/wg-watchdog.sh" ;;
    watchdog/wg-watchdog.service) printf '%s 644' "/etc/systemd/system/wg-watchdog.service" ;;
    watchdog/wg-watchdog.timer) printf '%s 644' "/etc/systemd/system/wg-watchdog.timer" ;;
    sysctl/99-bbr.conf) printf '%s 644' "/etc/sysctl.d/99-bbr.conf" ;;
    sysctl/99-network-tuning.conf) printf '%s 644' "/etc/sysctl.d/99-network-tuning.conf" ;;
    manifest/enabled.txt|manifest/up.txt) printf '%s 600' "" ;;
    wireguard/*.conf)
      base=$(basename "$rel" .conf)
      validate_name "$base" || return 1
      printf '%s 600' "$WG_DIR/$base.conf" ;;
    *.conf)
      case "$rel" in */*) return 1 ;; esac
      base=$(basename "$rel" .conf)
      validate_name "$base" || return 1
      printf '%s 600' "$WG_DIR/$base.conf" ;;
    *) return 1 ;;
  esac
}

# validate_archive FILE: list entries safely BEFORE extraction.
# Prints "type<TAB>size<TAB>path" per entry (type f or d). Rejects
# non-regular entries (symlink/hardlink/device/FIFO/...), absolute or
# traversing paths, control characters, duplicates (by path and by
# tunnel-conf basename), and size/count cap violations.
validate_archive() {
  local file="$1"
  [ -f "$file" ] || return 1
  local asz; asz=$(stat -c %s "$file" 2>/dev/null || echo 0)
  if [ "$asz" -gt "$STATE_MAX_ARCHIVE" ]; then
    echo "archive too large ($asz bytes)" >&2; return 1
  fi
  command -v python3 >/dev/null 2>&1 || { echo "python3 is required to validate backups safely" >&2; return 1; }
  STATE_MAX_ENTRIES="$STATE_MAX_ENTRIES" STATE_MAX_FILE="$STATE_MAX_FILE" \
  STATE_MAX_TOTAL="$STATE_MAX_TOTAL" python3 - "$file" <<'PYEOF'
import os, sys, tarfile
path = sys.argv[1]
max_entries = int(os.environ["STATE_MAX_ENTRIES"])
max_file = int(os.environ["STATE_MAX_FILE"])
max_total = int(os.environ["STATE_MAX_TOTAL"])
try:
    tf = tarfile.open(path, "r:*")
    members = tf.getmembers()
except Exception as e:
    print(f"cannot read archive: {e}", file=sys.stderr); sys.exit(1)
if len(members) > max_entries:
    print(f"too many entries ({len(members)} > {max_entries})", file=sys.stderr); sys.exit(1)
seen = set(); conf_base = set(); total = 0
for m in members:
    name = m.name
    if name.startswith("./"):
        name = name[2:]
    if not name or name == ".":
        continue
    if any(ord(c) < 32 or ord(c) == 127 for c in name) or "\\" in name:
        print(f"unsafe characters in entry: {name!r}", file=sys.stderr); sys.exit(1)
    if name.startswith("/") or name.startswith("../") or "/../" in name or name.endswith("/..") or name == "..":
        print(f"unsafe path in archive: {name}", file=sys.stderr); sys.exit(1)
    norm = name.rstrip("/")
    if norm in seen:
        print(f"duplicate entry in archive: {name}", file=sys.stderr); sys.exit(1)
    seen.add(norm)
    if m.isdir():
        print(f"d\t0\t{norm}")
        continue
    if not m.isreg():
        kind = ("symlink" if m.issym() else "hardlink" if m.islnk() else
                "device" if m.isdev() else "fifo" if m.isfifo() else "non-regular")
        print(f"refused {kind} entry in archive: {name}", file=sys.stderr); sys.exit(1)
    if m.linkname:
        print(f"refused linked entry in archive: {name}", file=sys.stderr); sys.exit(1)
    if m.size < 0 or m.size > max_file:
        print(f"entry too large: {name} ({m.size} bytes)", file=sys.stderr); sys.exit(1)
    total += m.size
    if total > max_total:
        print("archive contents too large in total", file=sys.stderr); sys.exit(1)
    if norm.endswith(".conf"):
        base = norm.rsplit("/", 1)[-1]
        # sysctl/watchdog .conf files are not tunnel configs
        if not norm.startswith(("sysctl/", "watchdog/")):
            if base in conf_base:
                print(f"duplicate tunnel config in archive: {base}", file=sys.stderr); sys.exit(1)
            conf_base.add(base)
    print(f"f\t{m.size}\t{norm}")
PYEOF
}

# make_state_backup DEST: full-state tar.gz at DEST (unique path from
# the caller), verified by listing it back. Returns non-zero on any
# failure so callers abort before destructive work.
make_state_backup() {
  local dest="$1" stage rc=0 f base
  stage=$(mktemp -d) || return 1
  mkdir -p "$stage/wireguard" "$stage/watchdog" "$stage/sysctl" "$stage/manifest" || rc=1
  collect_tunnel_confs
  local -a names=()
  if [ $rc -eq 0 ]; then
    for f in "${TUNNEL_CONFS[@]}"; do
      base=$(basename "$f")
      cp -f "$f" "$stage/wireguard/$base" || rc=1
      names+=("$(basename "$f" .conf)")
    done
    for f in .wgm-panel.json .wgm-panel-cert.pem .wgm-panel-key.pem \
             .wgm-panel-history.db .wgm-panel-audit.log .outbound-update.conf; do
      if [ -f "$WG_DIR/$f" ]; then cp -f "$WG_DIR/$f" "$stage/wireguard/$f" || rc=1; fi
    done
    [ -f /usr/local/bin/wg-watchdog.sh ] && { cp -f /usr/local/bin/wg-watchdog.sh "$stage/watchdog/" || rc=1; }
    [ -f /etc/systemd/system/wg-watchdog.service ] && { cp -f /etc/systemd/system/wg-watchdog.service "$stage/watchdog/" || rc=1; }
    [ -f /etc/systemd/system/wg-watchdog.timer ] && { cp -f /etc/systemd/system/wg-watchdog.timer "$stage/watchdog/" || rc=1; }
    [ -f /etc/sysctl.d/99-bbr.conf ] && { cp -f /etc/sysctl.d/99-bbr.conf "$stage/sysctl/" || rc=1; }
    [ -f /etc/sysctl.d/99-network-tuning.conf ] && { cp -f /etc/sysctl.d/99-network-tuning.conf "$stage/sysctl/" || rc=1; }
    : > "$stage/manifest/enabled.txt"; : > "$stage/manifest/up.txt"
    local n
    for n in "${names[@]}"; do
      tunnel_state "$n"
      [ "$TS_ENABLED" = "1" ] && printf '%s\n' "$n" >> "$stage/manifest/enabled.txt"
      [ "$TS_UP" = "1" ] && printf '%s\n' "$n" >> "$stage/manifest/up.txt"
    done
  fi
  if [ $rc -eq 0 ]; then
    ( umask 077; tar -czf "$dest" -C "$stage" wireguard watchdog sysctl manifest ) || rc=1
  fi
  rm -rf "$stage"
  if [ $rc -ne 0 ] || [ ! -s "$dest" ]; then rm -f "$dest"; return 1; fi
  chmod 600 "$dest" || { rm -f "$dest"; return 1; }
  # verify: the archive must list and validate cleanly
  if ! validate_archive "$dest" >/dev/null 2>&1; then rm -f "$dest"; return 1; fi
  return 0
}

# extract_validated_archive FILE TMPDIR: validate, then extract with
# --no-same-owner --no-same-permissions; refuse anything non-regular
# that still appears. Caller owns TMPDIR cleanup.
extract_validated_archive() {
  local file="$1" tmpdir="$2" listing
  listing=$(validate_archive "$file") || return 1
  printf '%s' "$listing" > "$tmpdir/.listing"
  tar -xf "$file" -C "$tmpdir" --no-same-owner --no-same-permissions 2>/dev/null || return 1
  if [ -n "$(find "$tmpdir" ! -type f ! -type d -print -quit 2>/dev/null)" ]; then
    echo "refused: archive contains links/devices/FIFOs" >&2
    return 1
  fi
  return 0
}

# install_state_file SRC DEST MODE: checked atomic-ish install
install_state_file() {
  local src="$1" dest="$2" mode="$3" tmp
  [ -f "$src" ] && [ ! -L "$src" ] || return 1
  mkdir -p "$(dirname "$dest")" || return 1
  tmp=$(mktemp "$(dirname "$dest")/.wgm-restore-XXXXXX") || return 1
  if ! cp -f "$src" "$tmp" || ! chmod "$mode" "$tmp" || ! cmp -s "$src" "$tmp"; then
    rm -f "$tmp"; return 1
  fi
  mv -f "$tmp" "$dest" || { rm -f "$tmp"; return 1; }
  chmod "$mode" "$dest" || return 1
  return 0
}

# backup_menu : Backup & Restore submenu
backup_menu() {
  header
  ui_title "Backup & Restore" "Tunnels + Panel/Watchdog/Sysctl Settings"
  ui_item 1 "Create Backup"  "into /root"
  ui_item 2 "Restore Backup" "from the folder or a path"
  echo ""
  local ch
  read_choice ch 2 create backup restore
  case $ch in
    1|create|backup) backup_export ;;
    2|restore) restore_backup ;;
    0|"") ;;
  esac
}

# restore_backup : restore tunnels + panel/watchdog/sysctl/update
# settings from a backup. Accepts .tar.gz/.tgz/.tar archives and the
# wg-migrate-*.sh script (its embedded base64 payload; the script is
# never executed). Only allowlisted regular files are restored.
_restore_backup_impl() {
  header
  ui_title "Backup & Restore" "Restore From A Backup File"
  # latest backup, spaces-safe (compare mtimes, no ls word-splitting)
  local -a cand=(/root/wg-backup-*.tar.gz /root/wg-migrate-*.sh)
  local latest="" latest_m=0 f m
  for f in "${cand[@]}"; do
    [ -f "$f" ] || continue
    m=$(stat -c %Y "$f" 2>/dev/null || echo 0)
    if [ "$m" -ge "$latest_m" ]; then latest_m="$m"; latest="$f"; fi
  done
  if [ -n "$latest" ]; then
    printf '  %sLatest backup:%s %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$latest" "$NC"
    printf '  %sPress Enter to use it, or type another path.%s\n' "$GRAY" "$NC"
  else
    printf '  %sType the path of a .tar.gz backup or wg-migrate-*.sh file.%s\n' "$GRAY" "$NC"
  fi
  echo ""
  local file=""
  prompt_read file "  Backup file: " || return
  [ -z "$file" ] && file="$latest"
  if [ -z "$file" ] || [ ! -f "$file" ]; then
    printf '  %s✗ Backup file not found%s\n' "$RED" "$NC"; pause; return
  fi
  # resolve to a plain archive (migrate script: embedded payload only,
  # the script itself is never executed)
  local archive="$file" tmp_payload=""
  case "$file" in
    *.tar.gz|*.tgz|*.tar) ;;
    *.sh)
      tmp_payload=$(mktemp) || { pause; return; }
      grep -oE 'echo "[A-Za-z0-9+/=]+" \| base64 -d' "$file" 2>/dev/null | head -1 \
        | sed -E 's/^echo "([A-Za-z0-9+/=]+)".*/\1/' | base64 -d > "$tmp_payload" 2>/dev/null
      if [ ! -s "$tmp_payload" ]; then
        printf '  %s✗ Could not read backup contents%s\n' "$RED" "$NC"
        rm -f "$tmp_payload"; pause; return
      fi
      archive="$tmp_payload" ;;
    *)
      printf '  %s✗ Unsupported file (use .tar.gz or wg-migrate-*.sh)%s\n' "$RED" "$NC"
      pause; return ;;
  esac
  # validate every entry BEFORE extraction: regular files/dirs only,
  # no links/devices/FIFOs, no traversal, no duplicates, size/count
  # caps, allowlisted paths, tunnel basenames pass validate_name.
  local listing
  if ! listing=$(validate_archive "$archive"); then
    printf '  %s✗ Refused unsafe or unreadable backup (see above)%s\n' "$RED" "$NC"
    [ -n "$tmp_payload" ] && rm -f "$tmp_payload"
    pause; return
  fi
  local -a rels=() names=()
  local typ sz rel dest_mode
  while IFS=$'\t' read -r typ sz rel; do
    [ "$typ" = "f" ] || continue
    case "$rel" in wgtest.conf|wireguard/wgtest.conf) continue ;; esac
    if ! dest_mode=$(state_rel_dest "$rel"); then
      printf '  %s✗ Refused entry in backup: %s%s\n' "$RED" "$rel" "$NC"
      [ -n "$tmp_payload" ] && rm -f "$tmp_payload"
      pause; return
    fi
    rels+=("$rel")
    case "$rel" in
      wireguard/*.conf) names+=("$(basename "$rel" .conf)") ;;
      *.conf) case "$rel" in */*) ;; *) names+=("$(basename "$rel" .conf)") ;; esac ;;
    esac
  done <<< "$listing"
  if [ "${#rels[@]}" -eq 0 ]; then
    printf '  %s✗ Nothing restorable in this backup%s\n' "$RED" "$NC"
    [ -n "$tmp_payload" ] && rm -f "$tmp_payload"
    pause; return
  fi
  # extract to a temp dir for inspection (still nothing installed)
  local tmpdir; tmpdir=$(mktemp -d) || { [ -n "$tmp_payload" ] && rm -f "$tmp_payload"; pause; return; }
  if ! extract_validated_archive "$archive" "$tmpdir"; then
    printf '  %s✗ Refused: backup failed extraction checks%s\n' "$RED" "$NC"
    rm -rf "$tmpdir"; [ -n "$tmp_payload" ] && rm -f "$tmp_payload"
    pause; return
  fi
  [ -n "$tmp_payload" ] && rm -f "$tmp_payload"
  # duplicate/invalid routing marks among restored + surviving tunnels
  local n mk
  local -A seen_mark=()
  collect_tunnel_confs
  for f in "${TUNNEL_CONFS[@]}"; do
    n=$(basename "$f" .conf)
    case " ${names[*]} " in *" $n "*) continue ;; esac
    mk=$(get_mark "$f")
    [ -n "$mk" ] && seen_mark["$mk"]="$n"
  done
  local -a hook_names=()
  for n in "${names[@]}"; do
    local src="$tmpdir/wireguard/$n.conf"
    [ -f "$src" ] || src="$tmpdir/$n.conf"
    if [ ! -f "$src" ] || [ -L "$src" ]; then
      printf '  %s✗ Missing config in backup: %s%s\n' "$RED" "$n" "$NC"
      rm -rf "$tmpdir"; pause; return
    fi
    mk=$(get_mark "$src")
    if grep -qiE '^[[:space:]]*(PostUp|PreUp|PostDown|PreDown)[[:space:]]*=' "$src"; then
      hook_names+=("$n")
      if [ -z "$mk" ] && grep -qiE 'fwmark[[:space:]]+[0-9]+' "$src"; then
        printf '  %s✗ Refused %s: invalid table/mark in config%s\n' "$RED" "$n" "$NC"
        rm -rf "$tmpdir"; pause; return
      fi
    fi
    if [ -n "$mk" ]; then
      if [ -n "${seen_mark[$mk]:-}" ]; then
        printf '  %s✗ Refused: table/mark %s already used by %s%s\n' "$RED" "$mk" "${seen_mark[$mk]}" "$NC"
        rm -rf "$tmpdir"; pause; return
      fi
      seen_mark["$mk"]="$n"
    fi
  done
  echo ""
  printf '  %sTunnels in this backup:%s\n' "$LIGHT" "$NC"
  for n in "${names[@]}"; do printf '    %s●%s %s%s%s\n' "$GREEN" "$NC" "$LIGHT" "$n" "$NC"; done
  if [ "${#rels[@]}" -gt "${#names[@]}" ]; then
    printf '  %sPlus panel/watchdog/sysctl/update settings from the backup.%s\n' "$GRAY" "$NC"
  fi
  echo ""
  printf '  %s!%s %sSame-name tunnels will be overwritten. Current state is backed up first.%s\n' "$YELLOW" "$NC" "$GRAY" "$NC"
  if [ "${#hook_names[@]}" -gt 0 ]; then
    printf '  %s! WARNING: %s contain(s) PostUp/PreUp/PostDown/PreDown hooks.%s\n' "$RED" "${hook_names[*]}" "$NC"
    printf '  %s  Hooks run as ROOT when a tunnel starts/stops. Only restore backups you trust.%s\n' "$RED" "$NC"
  fi
  case " ${rels[*]} " in
    *" watchdog/wg-watchdog.sh "*)
      printf '  %s! WARNING: the watchdog script in this backup also runs as ROOT.%s\n' "$RED" "$NC" ;;
  esac
  if ! bp_confirm "Restore ${#names[@]} tunnel(s) and settings?"; then
    rm -rf "$tmpdir"; return
  fi
  if [ "${#hook_names[@]}" -gt 0 ]; then
    if ! bp_confirm "Really restore configs whose hooks execute as root?"; then
      rm -rf "$tmpdir"; return
    fi
  fi
  # back up current full state first; abort if that fails
  mkdir -p "$WG_DIR" || { rm -rf "$tmpdir"; pause; return; }
  local pre
  pre=$(unique_file /root "wg-backup-before-restore-" ".tar.gz") || { rm -rf "$tmpdir"; pause; return; }
  if ! make_state_backup "$pre"; then
    printf '  %s✗ Could not back up current state - restore stopped%s\n' "$RED" "$NC"
    rm -rf "$tmpdir"; pause; return
  fi
  printf '  %sCurrent state backed up:%s %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$pre" "$NC"
  # prior up/enabled: live state wins; manifest fills in new tunnels
  local -A was_up=() was_en=() man_up=() man_en=()
  if [ -f "$tmpdir/manifest/up.txt" ]; then
    while IFS= read -r n; do validate_name "$n" && man_up["$n"]=1; done < "$tmpdir/manifest/up.txt"
  fi
  if [ -f "$tmpdir/manifest/enabled.txt" ]; then
    while IFS= read -r n; do validate_name "$n" && man_en["$n"]=1; done < "$tmpdir/manifest/enabled.txt"
  fi
  for n in "${names[@]}"; do
    if [ -f "$WG_DIR/$n.conf" ]; then
      tunnel_state "$n"; was_up["$n"]="$TS_UP"; was_en["$n"]="$TS_ENABLED"
    else
      was_up["$n"]="${man_up[$n]:-0}"; was_en["$n"]="${man_en[$n]:-0}"
    fi
    if [ "${was_up[$n]}" = "1" ] && ip link show "$n" >/dev/null 2>&1; then
      wg-quick down "$n" >/dev/null 2>&1 || printf '  %s! could not stop %s first%s\n' "$YELLOW" "$n" "$NC"
    fi
  done
  # install everything (checked); manifest files are not installed
  local rc=0 installed_units=0 installed_sysctl=0
  for rel in "${rels[@]}"; do
    case "$rel" in manifest/*) continue ;; esac
    dest_mode=$(state_rel_dest "$rel") || { rc=1; continue; }
    local dest="${dest_mode% *}" mode="${dest_mode##* }"
    if ! install_state_file "$tmpdir/$rel" "$dest" "$mode"; then
      printf '  %s✗ Failed to restore %s%s\n' "$RED" "$rel" "$NC"
      rc=1
    fi
    case "$rel" in watchdog/*.service|watchdog/*.timer) installed_units=1 ;; sysctl/*) installed_sysctl=1 ;; esac
  done
  rm -rf "$tmpdir"
  [ "$installed_units" = "1" ] && { systemctl daemon-reload >/dev/null 2>&1 || rc=1; }
  [ "$installed_sysctl" = "1" ] && { sysctl --system >/dev/null 2>&1 || printf '  %s! sysctl reload had warnings%s\n' "$YELLOW" "$NC"; }
  # restore exactly the prior up/enabled state per tunnel
  for n in "${names[@]}"; do
    if restore_tunnel_state "$n" "${was_up[$n]}" "${was_en[$n]}"; then
      if [ "${was_up[$n]}" = "1" ]; then
        printf '  %s%s%s %srestored and restarted%s\n' "$LIGHT" "$n" "$NC" "$GRAY" "$NC"
      else
        printf '  %s%s%s %srestored (stays down)%s\n' "$LIGHT" "$n" "$NC" "$GRAY" "$NC"
      fi
    else
      printf '  %s!%s %s%s%s %srestored, but state could not be restored%s\n' "$YELLOW" "$NC" "$LIGHT" "$n" "$NC" "$GRAY" "$NC"
      rc=1
    fi
  done
  echo ""
  if [ $rc -eq 0 ]; then result_ok "Restore Complete."
  else result_err "Restore Finished With Errors. Pre-restore backup: $pre"; fi
  pause
}

_backup_export_impl() {
  header
  ui_title "Backup & Restore" "tunnels + panel/watchdog/sysctl/update settings"
  collect_tunnel_confs
  if [ "${#TUNNEL_CONFS[@]}" -eq 0 ]; then
    printf '  %sNo tunnels%s\n' "$RED" "$NC"; pause; return
  fi
  # full-state tar (verified, unique name)
  local TAR_FILE
  TAR_FILE=$(unique_file /root "wg-backup-" ".tar.gz") || { result_err "Backup Failed."; pause; return; }
  if ! make_state_backup "$TAR_FILE"; then
    result_err "Backup Failed."
    pause; return
  fi
  # migrate script: tunnel configs only (payload), checked + verified
  local -a bases=()
  local c
  for c in "${TUNNEL_CONFS[@]}"; do bases+=("$(basename "$c")"); done
  local PAYLOAD
  if ! PAYLOAD=$(tar -czf - -C "$WG_DIR" -- "${bases[@]}" | base64 -w0) || [ -z "$PAYLOAD" ]; then
    result_err "Backup Failed (migrate payload)."
    printf '  %sFull-state backup kept: %s%s\n' "$GRAY" "$TAR_FILE" "$NC"
    pause; return
  fi
  local OUT_FILE
  OUT_FILE=$(unique_file /root "wg-migrate-" ".sh") || { result_err "Backup Failed."; pause; return; }
  local oldumask; oldumask=$(umask); umask 077
  local rc=0
  cat > "$OUT_FILE" << OUTER_EOF || rc=1
#!/bin/bash
set -e
shopt -s nullglob
export DEBIAN_FRONTEND=noninteractive
sudo apt update -qq && sudo apt install -y wireguard wireguard-tools
sudo mkdir -p /etc/wireguard
sudo tee /etc/sysctl.d/99-network-tuning.conf >/dev/null <<'SYSCTL_EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.core.rmem_max=26214400
net.core.wmem_max=26214400
net.ipv4.tcp_rmem=4096 87380 26214400
net.ipv4.tcp_wmem=4096 65536 26214400
net.netfilter.nf_conntrack_max=131072
net.core.somaxconn=4096
SYSCTL_EOF
sudo sysctl --system >/dev/null 2>&1 || true
sudo modprobe tcp_bbr 2>/dev/null || true
grep -q tcp_bbr /etc/modules-load.d/modules.conf 2>/dev/null || echo tcp_bbr | sudo tee -a /etc/modules-load.d/modules.conf >/dev/null
echo "$PAYLOAD" | base64 -d | sudo tar -xzf - -C /etc/wireguard --no-same-owner --no-same-permissions
for conf in /etc/wireguard/*.conf; do
  name=\$(basename "\$conf" .conf)
  [ "\$name" = "wgtest" ] && continue
  [[ "\$name" =~ ^[a-zA-Z0-9_-]+\$ ]] || continue
  sudo chmod 600 "\$conf"
  sudo wg-quick up "\$name" 2>&1 | tail -3
  sudo systemctl enable "wg-quick@\$name" 2>/dev/null || true
done
OUTER_EOF
  umask "$oldumask"
  if [ $rc -ne 0 ] || ! chmod 700 "$OUT_FILE" || ! bash -n "$OUT_FILE" 2>/dev/null; then
    rm -f "$OUT_FILE"
    result_err "Backup Failed (migrate script)."
    printf '  %sFull-state backup kept: %s%s\n' "$GRAY" "$TAR_FILE" "$NC"
    pause; return
  fi
  result_ok "Backup Saved."
  printf '  %s%s (full state: tunnels, panel, watchdog, sysctl, update repo)%s\n' "$GRAY" "$TAR_FILE" "$NC"
  printf '  %s%s (migrate script: tunnels + sysctl only)%s\n' "$GRAY" "$OUT_FILE" "$NC"
  echo ""
  printf '%sCopy the migrate script to the new server and run it there, or Restore the tar here.%s\n' "$GRAY" "$NC"
  printf '  %s!%s %sThey contain your private keys: delete after use.%s\n' "$YELLOW" "$NC" "$GRAY" "$NC"
  printf '  %s!%s %sA key must not be active on two servers at once - stop these tunnels first.%s\n' "$YELLOW" "$NC" "$GRAY" "$NC"
  pause
}

# ==================================================
# 17) REMOVE ONE
# ==================================================
_remove_tunnel_impl() {
  local name="$1"
  [ -z "$name" ] && return
  validate_name "$name" || return
  echo ""
  bp_confirm "Delete $name?" || return
  local mark; mark=$(get_mark "$WG_DIR/$name.conf")
  # checked backup before destructive removal
  local bak
  bak=$(unique_file /root "wg-backup-before-remove-$name-" ".tar.gz") || { result_err "Backup Failed. Nothing removed."; pause; return; }
  if ! make_state_backup "$bak"; then
    result_err "Backup Failed. Nothing removed."
    pause; return
  fi
  printf '  %sBackup: %s%s\n' "$GRAY" "$bak" "$NC"
  local rc=0
  if ip link show "$name" >/dev/null 2>&1; then wg-quick down "$name" >/dev/null 2>&1 || rc=1; fi
  systemctl disable "wg-quick@$name" >/dev/null 2>&1 || true
  if [ -n "$mark" ]; then clear_mark_rules "$mark" || rc=1; fi
  rm -f "$WG_DIR/$name.conf" || rc=1
  if [ $rc -eq 0 ] && [ ! -e "$WG_DIR/$name.conf" ]; then
    result_ok "$name Removed."
  else
    result_err "$name Removal Incomplete."
  fi
  pause
}

# ==================================================
# 18) REMOVE ALL
# ==================================================
_remove_all_impl() {
  header
  ui_title "Remove ALL tunnels"
  collect_tunnel_confs
  if [ "${#TUNNEL_CONFS[@]}" -eq 0 ]; then
    printf '  %sNone%s\n' "$YELLOW" "$NC"; pause; return
  fi
  local conf
  for conf in "${TUNNEL_CONFS[@]}"; do
    printf '  %s●%s %s%s%s\n' "$RED" "$NC" "$LIGHT" "$(basename "$conf" .conf)" "$NC"
  done
  echo ""
  local confirm=""
  prompt_read confirm "${RED}Type 'DELETE ALL':${NC} " || { result_ok "Cancelled"; pause; return; }
  if [ "$confirm" != "DELETE ALL" ]; then
    result_ok "Cancelled"
    pause; return
  fi
  local backup
  backup=$(unique_file /root "wg-backup-before-remove-all-" ".tar.gz") || { result_err "Backup Failed. Nothing removed."; pause; return; }
  if ! make_state_backup "$backup"; then
    result_err "Backup Failed. Nothing removed."
    pause; return
  fi
  local rc=0
  for conf in "${TUNNEL_CONFS[@]}"; do
    local name mk
    name=$(basename "$conf" .conf)
    mk=$(get_mark "$conf")
    if ip link show "$name" >/dev/null 2>&1; then wg-quick down "$name" >/dev/null 2>&1 || rc=1; fi
    systemctl disable "wg-quick@$name" >/dev/null 2>&1 || true
    ip link delete "$name" >/dev/null 2>&1 || true
    if [ -n "$mk" ]; then clear_mark_rules "$mk" || rc=1; fi
    rm -f "$WG_DIR/$name.conf" || rc=1
    printf '  %sremoved%s %s%s%s\n' "$YELLOW" "$NC" "$PINK" "$name" "$NC"
  done
  echo ""
  if [ $rc -eq 0 ]; then result_ok "All Tunnels Removed."
  else result_err "Removal Finished With Errors."; fi
  printf '  %sBackup: %s%s\n' "$GRAY" "$backup" "$NC"
  pause
}

# ==================================================
# MANAGE  (pick a tunnel, then act on it)
# ==================================================
# v6_enabled : IPv6 is switched on in this server's kernel (needed to give a tunnel an IPv6 route)
v6_enabled() {
  [ -f /proc/net/if_inet6 ] && [ "$(cat /proc/sys/net/ipv6/conf/all/disable_ipv6 2>/dev/null)" = "0" ]
}

# tunnel_has_v6 NAME : this tunnel routes IPv6 too
tunnel_has_v6() { grep -q 'ip -6 route add ::/0 dev' "$WG_DIR/$1.conf" 2>/dev/null; }

# clear_mark_rules MARK : remove the fwmark rule + routes of a table (no stale "used" table)
clear_mark_rules() {
  local m="$1"
  if ! valid_mark "$m"; then
    [ -n "$m" ] && printf '  %s! refusing to clear rules for invalid mark: %s%s\n' "$YELLOW" "$m" "$NC" >&2
    return 1
  fi
  local _i=0
  while [ $_i -lt 20 ] && ip rule del fwmark "$m" table "$m" 2>/dev/null; do _i=$((_i+1)); done
  ip route flush table "$m" 2>/dev/null || return 1
  _i=0
  while [ $_i -lt 20 ] && ip -6 rule del fwmark "$m" table "$m" 2>/dev/null; do _i=$((_i+1)); done
  ip -6 route flush table "$m" 2>/dev/null || true
  return 0
}

# ensure_failclosed MARK : traffic with this mark is dropped (not sent out directly) while its tunnel is down
ensure_failclosed() {
  local m="$1" conf="${2:-}" rc=0
  if ! valid_mark "$m"; then
    [ -n "$m" ] && printf '  %s! refusing fail-closed for invalid mark: %s%s\n' "$YELLOW" "$m" "$NC" >&2
    return 1
  fi
  ip route replace blackhole 0.0.0.0/0 metric 4000 table "$m" 2>/dev/null || rc=1
  if ! ip rule show 2>/dev/null | grep -qE "lookup ${m}( |$)"; then
    ip rule add fwmark "$m" table "$m" 2>/dev/null || rc=1
  fi
  if [ -n "$conf" ] && grep -q 'ip -6 rule add' "$conf" 2>/dev/null; then
    ip -6 route replace blackhole ::/0 metric 4000 table "$m" 2>/dev/null || rc=1
    if ! ip -6 rule show 2>/dev/null | grep -qE "lookup ${m}( |$)"; then
      ip -6 rule add fwmark "$m" table "$m" 2>/dev/null || rc=1
    fi
  fi
  return $rc
}

_toggle_tunnel_impl() {
  local name="$1" mark rc=0
  validate_name "$name" || return
  mark=$(get_mark "$WG_DIR/$name.conf")
  if ip link show "$name" >/dev/null 2>&1; then
    wg-quick down "$name" >/dev/null 2>&1 || rc=1
    systemctl disable "wg-quick@$name" >/dev/null 2>&1 || rc=1
    if [ -n "$mark" ]; then ensure_failclosed "$mark" "$WG_DIR/$name.conf" || rc=1; fi
    if [ $rc -eq 0 ]; then result_ok "$name Stopped."
    else result_err "$name Stop Incomplete."; fi
  else
    if bring_up "$name"; then result_ok "$name Started."
    else result_err "$name Failed To Start."; fi
  fi
  pause
}

manage_tunnel() {
  local name="$1" choice st endpoint mark ts hs tot cc ip _ru
  while true; do
    [ -f "$WG_DIR/$name.conf" ] || return
    header
    endpoint=$(get_field "$WG_DIR/$name.conf" "Endpoint"); ip=${endpoint%%:*}
    cc=$(get_country "$ip"); mark=$(get_mark "$WG_DIR/$name.conf")
    if ip link show "$name" >/dev/null 2>&1; then
      st="${GREEN}● UP${NC}"
      ts=$(get_handshake_ts "$name"); hs="$(hs_color "$ts")${GRAY} ago${NC}"; tot=$(get_total "$name")
    else
      st="${RED}○ DOWN${NC}"; hs="${GRAY}-${NC}"; tot="${GRAY}-${NC}"
    fi
    ui_title "Manage" "$name"
    ui_line "${st}  ${PINK}${name}${NC}  ${WHITE}${cc}${NC}"
    ui_sep
    ui_line "${GRAY}endpoint   ${NC}${LIGHT}${endpoint}${NC}"
    ui_line "${GRAY}table      ${NC}${LIGHT}${mark:-?}${NC}"
    if tunnel_has_v6 "$name"; then ui_line "${GRAY}ipv6       ${NC}${GREEN}enabled${NC}"; else ui_line "${GRAY}ipv6       ${NC}${LIGHT}off (IPv4 only)${NC}"; fi
    ui_line "${GRAY}handshake  ${NC}${hs}"
    ui_line "${GRAY}traffic    ${NC}${tot}"
    ui_sep
    ui_cmd 1 "toggle"  "Bring the tunnel up / down" "$GREEN"
    ui_cmd 2 "rename"  "Rename the tunnel"
    ui_cmd 3 "replace" "Swap endpoint / key"
    ui_cmd 4 "logs"    "View service logs" "$GREEN"
    ui_cmd 5 "remove"  "Delete this tunnel" "$RED" "$RED"
    ui_cmd 6 "check"   "Test routing and IPv6 of this tunnel" "$GREEN"
    ui_cmd 7 "restart" "Restart (fixes an up-but-dead tunnel)" "$GREEN"
    echo ""
    read_choice choice 7 toggle rename replace logs remove check restart
    case "$choice" in
      1|toggle) toggle_tunnel "$name" ;;
      2|rename) LAST_RENAMED=""; rename_tunnel "$name"; [ -n "$LAST_RENAMED" ] && name="$LAST_RENAMED" ;;
      3|replace) replace_tunnel "$name" ;;
      4|logs) view_logs "$name" ;;
      5|remove) remove_tunnel "$name" ;;
      6|check) header; CHECK_BAD=0; check_tunnel "$name"; pause ;;
      7|restart)
        tunnel_state "$name"
        if [ "$TS_ENABLED" = "1" ]; then _ru=""; else _ru="noenable"; fi
        if bring_up "$name" "$_ru"; then
          result_ok "$name Restarted."
        else
          result_err "$name Restart Failed."
        fi
        pause ;;
      0|"") return ;;
    esac
  done
}

manage_menu() {
  local sel conf name endpoint ip cc i nm st
  while true; do
    header
    ui_title "Manage Tunnels"
    collect_tunnel_confs
    if [ "${#TUNNEL_CONFS[@]}" -eq 0 ]; then
      printf '  %sNo tunnels%s\n' "$RED" "$NC"; pause; return
    fi
    i=1
    local -a names=()
    for conf in "${TUNNEL_CONFS[@]}"; do
      name=$(basename "$conf" .conf)
      names[$i]="$name"
      endpoint=$(get_field "$conf" "Endpoint"); ip=${endpoint%:*}
      cc=$(get_country "$ip")
      printf -v nm '%-17s' "$name"
      if ip link show "$name" >/dev/null 2>&1; then st="${GREEN}●${NC}"; nav_add "$i" "● $name" "${cc:-??}  $endpoint"
      else st="${RED}○${NC}"; nav_add "$i" "○ $name" "${cc:-??}  $endpoint"; fi
      printf '  %s%02d ─%s %s %s%s%s %s%-3s%s %s%s%s\n' "$GRAY" "$i" "$NC" "$st" "$WHITE" "$nm" "$NC" "$GRAY" "${cc:-??}" "$NC" "$GRAY" "$endpoint" "$NC"
      i=$((i+1))
    done
    ui_sep
    ui_cmd x "remove-all" "Delete ALL tunnels" "$RED" "$RED"
    echo ""
    read_choice sel "$((i-1))" x X remove-all
    case "$sel" in
      0|"") return ;;
      x|X|remove-all) remove_all ;;
      *) if [ -n "${names[$sel]:-}" ]; then manage_tunnel "${names[$sel]}"
         else invalid_choice "$((i-1))"; pause; fi ;;
    esac
  done
}

# migrate_configs : bring tunnel configs made by older versions to the current routing rules
# conf_needs_migration CONF : old routing rules, or no IPv6 handling although this server has IPv6
conf_needs_migration() {
  local c="$1"
  grep -qE '^PostUp = .*ip rule add fwmark [0-9]+ table [0-9]+' "$c" 2>/dev/null || return 1
  grep -q blackhole "$c" || return 0
  if v6_enabled && ! grep -q 'ip -6 rule add' "$c"; then return 0; fi
  return 1
}

# apply_routes_live NAME CONF MARK : run the routing commands of the config NOW, without restarting the tunnel
apply_routes_live() {
  local name="$1" conf="$2" mk="$3" line cmd
  validate_name "$name" || return 1
  valid_mark "$mk" || return 1
  local rc=0
  while IFS= read -r line; do
    cmd="${line#PostUp = }"
    cmd="${cmd//%i/$name}"
    # only the exact routing commands this tool generates; nothing else
    # from a config file is ever evaluated
    case "$cmd" in
      "ip route replace blackhole 0.0.0.0/0 metric 4000 table $mk") ;;
      "ip route add 0.0.0.0/0 dev $name table $mk") ;;
      "ip -6 route replace blackhole ::/0 metric 4000 table $mk") ;;
      "ip -6 route add ::/0 dev $name table $mk") ;;
      "while ip rule del fwmark $mk table $mk 2>/dev/null; do :; done; ip rule add fwmark $mk table $mk") ;;
      "while ip -6 rule del fwmark $mk table $mk 2>/dev/null; do :; done; ip -6 rule add fwmark $mk table $mk") ;;
      *) continue ;;
    esac
    eval "$cmd" >/dev/null 2>&1 || rc=1
  done < <(grep '^PostUp = ' "$conf")
  return $rc
}

# v6_addr_present NAME CONF : the tunnel interface already carries the IPv6 address of its config
v6_addr_present() {
  local a6
  a6=$(get_field "$2" "Address" | tr ',' '\n' | grep ':' | head -1 | sed 's/[[:space:]]//g; s|/.*||')
  [ -z "$a6" ] && return 0
  ip -6 addr show dev "$1" 2>/dev/null | grep -qi "inet6 ${a6}"
}

# migrate_configs : bring tunnel configs to the current routing rules
_migrate_configs_impl() {
  header
  ui_title "Migrate tunnels" "fail-closed + IPv6"
  local conf name ans backup tmp mk
  local -a old=()
  collect_tunnel_confs
  for conf in "${TUNNEL_CONFS[@]}"; do
    name=$(basename "$conf" .conf)
    conf_needs_migration "$conf" && old+=("$name")
  done
  if [ "${#old[@]}" -eq 0 ]; then
    printf '%s\n' "  ${GREEN}✓${NC} All tunnels already use the current rules"
    pause; return
  fi
  printf '%s\n' "  ${LIGHT}These tunnels can be updated:${NC}"
  printf '%s\n' "  ${GRAY}no leak when a tunnel drops, and IPv6 handled where this server has it.${NC}"
  printf '%s\n' "  ${GRAY}Running tunnels are updated live - no restart, no dropped connections.${NC}"
  echo ""
  for name in "${old[@]}"; do
    if ip link show "$name" >/dev/null 2>&1; then ui_line "${GREEN}●${NC} ${LIGHT}${name}${NC}  ${GRAY}running${NC}"
    else ui_line "${RED}○${NC} ${LIGHT}${name}${NC}  ${GRAY}down${NC}"; fi
  done
  echo ""
  prompt_read ans "  Update ${#old[@]} tunnel(s)? (y/N): " || return
  [[ "$ans" =~ ^[Yy]$ ]] || return
  backup=$(unique_file /root "wg-backup-before-migrate-" ".tar.gz") || { result_err "Backup Failed. Migration stopped."; pause; return; }
  if ! make_state_backup "$backup"; then
    result_err "Backup Failed. Migration stopped."
    pause; return
  fi
  printf '  %sbackup: %s%s\n' "$GRAY" "$backup" "$NC"
  echo ""
  for name in "${old[@]}"; do
    conf="$WG_DIR/$name.conf"; mk=$(get_mark "$conf")
    tunnel_state "$name"; local was_up="$TS_UP" was_en="$TS_ENABLED"
    if ! valid_mark "$mk"; then
      printf '  %s✗%s %s%s%s %sskipped (invalid table/mark)%s\n' "$RED" "$NC" "$PINK" "$name" "$NC" "$GRAY" "$NC"
      continue
    fi
    tmp=$(mktemp) || continue; chmod 600 "$tmp"
    if ! cp "$conf" "$tmp"; then rm -f "$tmp"; continue; fi
    sed -E -i \
      -e 's|^PostUp = ip route add 0\.0\.0\.0/0 dev %i table ([0-9]+)$|PostUp = ip route replace blackhole 0.0.0.0/0 metric 4000 table \1\nPostUp = ip route add 0.0.0.0/0 dev %i table \1|' \
      -e 's|^PostUp = ip rule add fwmark ([0-9]+) table ([0-9]+)$|PostUp = while ip rule del fwmark \1 table \2 2>/dev/null; do :; done; ip rule add fwmark \1 table \2|' \
      "$conf" || { cp "$tmp" "$conf"; rm -f "$tmp"; printf '  %s✗ %s unchanged (edit failed)%s\n' "$RED" "$name" "$NC"; continue; }
    # IPv6 (only when this server has it): routed when the config carries an IPv6 address, dropped otherwise
    if v6_enabled && ! grep -q 'ip -6 rule add' "$conf" && [ -n "$mk" ]; then
      if grep -qE '^Address *=.*:' "$conf"; then
        sed -i "/^PostUp = .*ip rule add fwmark/a PostUp = ip -6 route replace blackhole ::/0 metric 4000 table $mk\nPostUp = ip -6 route add ::/0 dev %i table $mk\nPostUp = while ip -6 rule del fwmark $mk table $mk 2>/dev/null; do :; done; ip -6 rule add fwmark $mk table $mk" "$conf"
      else
        sed -i "/^PostUp = .*ip rule add fwmark/a PostUp = ip -6 route replace blackhole ::/0 metric 4000 table $mk\nPostUp = while ip -6 rule del fwmark $mk table $mk 2>/dev/null; do :; done; ip -6 rule add fwmark $mk table $mk" "$conf"
      fi
    fi
    if ! grep -q blackhole "$conf"; then
      cp "$tmp" "$conf" || printf '  %s! could not restore %s%s\n' "$RED" "$name" "$NC"
      rm -f "$tmp"
      printf '%s\n' "  ${RED}✗${NC} ${PINK}$name${NC} ${GRAY}unchanged (unexpected config layout)${NC}"
      continue
    fi
    rm -f "$tmp"; chmod 600 "$conf"
    if ip link show "$name" >/dev/null 2>&1; then
      if tunnel_has_v6 "$name" && ! v6_addr_present "$name" "$conf"; then
        # the interface was brought up without its IPv6 address: only a restart can add it
        if restore_tunnel_state "$name" 1 "$was_en"; then printf '%s\n' "  ${GREEN}✓${NC} ${PINK}$name${NC} ${GRAY}updated and restarted (IPv6 address was missing)${NC}"
        else printf '%s\n' "  ${RED}✗${NC} ${PINK}$name${NC} ${GRAY}updated, but failed to restart${NC}"; fi
      else
        apply_routes_live "$name" "$conf" "$mk" || printf '  %s! live route update had errors for %s%s\n' "$YELLOW" "$name" "$NC"
        printf '%s\n' "  ${GREEN}✓${NC} ${PINK}$name${NC} ${GRAY}updated live (no restart)${NC}"
      fi
    else
      ensure_failclosed "$mk" "$conf" || printf '  %s! fail-closed setup had errors for %s%s\n' "$YELLOW" "$name" "$NC"
      printf '%s\n' "  ${GREEN}✓${NC} ${PINK}$name${NC} ${GRAY}updated (stays down, its marked traffic is dropped)${NC}"
    fi
  done
  pause
}

# ==================================================
# CHECK (compact: one line per tunnel, full details in a log file)
# ==================================================
CHECK_BAD=0
CHECK_WARN=0
CHECK_MODE="single"
CHECK_LOG=""
CHECK_NAME_W=18
CHECK_GLOBAL_DETAILS_DONE=0
CHECK_PROBLEM_LINES=()
CT_ISSUES=()
CT_NAME="" CT_TABLE="?" CT_UP=0 CT_HS="" CT_IP4="" CT_IP6=""
CT_BAD0=0 CT_WARN0=0

# check_log_init: start /root/wgm-check-<time>.log (falls back to /tmp)
check_log_init() {
  local dir="${WGM_CHECK_LOG_DIR:-/root}" ts
  ts=$(date +%Y%m%d-%H%M%S)
  CHECK_LOG="$dir/wgm-check-$ts.log"
  local i=2
  while [ -e "$CHECK_LOG" ]; do CHECK_LOG="$dir/wgm-check-$ts-$i.log"; i=$((i+1)); done
  if ! ( umask 077; : > "$CHECK_LOG" ) 2>/dev/null; then
    dir="${TMPDIR:-/tmp}"
    CHECK_LOG="$dir/wgm-check-$ts.log"
    i=2
    while [ -e "$CHECK_LOG" ]; do CHECK_LOG="$dir/wgm-check-$ts-$i.log"; i=$((i+1)); done
    ( umask 077; : > "$CHECK_LOG" ) 2>/dev/null || CHECK_LOG=""
  fi
  CHECK_GLOBAL_DETAILS_DONE=0
  if [ -n "$CHECK_LOG" ]; then
    chmod 600 "$CHECK_LOG" 2>/dev/null
    printf 'Outbound check - %s\n' "$(date '+%Y-%m-%d %H:%M:%S %Z')" >> "$CHECK_LOG"
  fi
}

check_log() {
  [ -n "${CHECK_LOG:-}" ] && printf '%s\n' "$*" >> "$CHECK_LOG"
  return 0
}

# check_short STATE TEXT: short problem summary (problem - fix) for one line
check_short() {
  case "$2" in
    *"no fwmark rule in this config"*) echo "no fwmark rule — migrate" ;;
    *"no handshake"*) echo "no handshake — restart/replace" ;;
    *"stale handshake"*) echo "stale handshake — restart/replace" ;;
    *"interface is down"*) echo "interface down — start it" ;;
    *"IPv6: marked traffic would leave through the main table"*) echo "IPv6 leak risk — migrate" ;;
    *"IPv4: marked traffic would LEAK"*) echo "IPv4 leak — migrate" ;;
    *"IPv6: marked traffic would LEAK"*) echo "IPv6 leak — migrate" ;;
    *"IPv4: marked traffic does NOT use"*) echo "IPv4 routing wrong — migrate" ;;
    *"IPv6: marked traffic does NOT use"*) echo "IPv6 routing wrong — migrate" ;;
    *"fwmark rule is missing"*) echo "fwmark rule missing — migrate" ;;
    *"duplicate fwmark rules"*) echo "duplicate fwmark rules — restart" ;;
    *"no blackhole route"*) echo "no blackhole — migrate" ;;
    *"IPv4: no answer through the tunnel"*) echo "no answer IPv4 — restart/replace" ;;
    *"IPv6: no answer through the tunnel"*) echo "no answer IPv6 — restart/replace" ;;
    *"cancelled"*) echo "cancelled" ;;
    *)
      local t="$2"
      t="${t%%  (*}"
      echo "$t"
      ;;
  esac
}

# chk STATE TEXT: record one check result (print only in single mode)
chk() {
  local state="$1" text="$2" sym col plain short
  case "$state" in
    ok)   sym="✓"; col="$GREEN" ;;
    bad)  sym="✗"; col="${BRED:-$RED}"; CHECK_BAD=$(( CHECK_BAD + 1 )) ;;
    warn) sym="!"; col="$YELLOW"; CHECK_WARN=$(( CHECK_WARN + 1 )) ;;
    *)    sym="·"; col="$GRAY" ;;
  esac
  if [ "$state" = "bad" ] || [ "$state" = "warn" ]; then
    short=$(check_short "$state" "$text")
    [ -n "$short" ] && CT_ISSUES+=("$short")
  fi
  plain=$(printf '%s' "$text" | sed $'s/\033\\[[0-9;]*m//g')
  check_log "   $sym $plain"
  if [ "$CHECK_MODE" != "compact" ]; then
    printf '  %s%s%s %s\n' "$col" "$sym" "$NC" "$plain"
  fi
  return 0
}

# check_issues_text: CT_ISSUES joined, no-answer IPv4+IPv6 combined
check_issues_text() {
  local out="" i has4=0 has6=0
  for i in "${CT_ISSUES[@]}"; do
    case "$i" in
      "no answer IPv4"*) has4=1 ;;
      "no answer IPv6"*) has6=1 ;;
    esac
  done
  for i in "${CT_ISSUES[@]}"; do
    if [ "$has4" -eq 1 ] && [ "$has6" -eq 1 ]; then
      case "$i" in
        "no answer IPv4"*) i="no answer IPv4/IPv6 — restart/replace" ;;
        "no answer IPv6"*) continue ;;
      esac
    fi
    if [ -z "$out" ]; then out="$i"; else out="$out · $i"; fi
  done
  printf '%s' "$out"
}

# check_finish_tunnel OWN_LOG CANCELLED: compact line / single summary + prompt
check_finish_tunnel() {
  local own_log="$1" cancelled="${2:-0}"
  local bad=$(( CHECK_BAD - CT_BAD0 )) warn=$(( CHECK_WARN - CT_WARN0 ))
  local sym col summary issues
  issues=$(check_issues_text)
  if [ "$bad" -gt 0 ]; then sym="✗"; col="${BRED:-$RED}"
  elif [ "$warn" -gt 0 ]; then sym="!"; col="$YELLOW"
  else sym="✓"; col="$GREEN"; fi

  if [ -n "$issues" ]; then
    summary="$issues"
  elif [ "$CT_UP" -eq 1 ]; then
    summary="IPv4 exit ${CT_IP4:-?}"
    [ -n "$CT_IP6" ] && summary="$summary · IPv6 exit $CT_IP6"
    [ -n "$CT_HS" ] && summary="$summary  handshake $CT_HS"
  else
    summary="down · fail-closed"
  fi

  check_log "  $sym $CT_NAME  table $CT_TABLE  $summary"
  check_log ""

  if [ "$CHECK_MODE" = "compact" ]; then
    printf '  %s%s%s %-*s table %-3s %s\n' "$col" "$sym" "$NC" "$CHECK_NAME_W" "$CT_NAME" "$CT_TABLE" "$summary"
    [ -n "$issues" ] && CHECK_PROBLEM_LINES+=("$CT_NAME: $issues")
    return 0
  fi

  echo ""
  if [ "$bad" -gt 0 ]; then
    printf '%s\n' "  ${RED}✗ ${bad} problem(s) found${NC}"
  elif [ "$warn" -gt 0 ]; then
    printf '%s\n' "  ${YELLOW}! ${warn} warning(s)${NC}"
  else
    printf '%s\n' "  ${GREEN}✓ Everything checks out${NC}"
  fi
  if [ -n "$CHECK_LOG" ]; then
    printf '%s\n' "  ${GRAY}Details saved to $CHECK_LOG${NC}"
    if [ "$cancelled" -ne 1 ] && bp_confirm "Show full details?"; then
      echo ""
      cat "$CHECK_LOG"
    fi
  fi
  [ "$own_log" -eq 1 ] && CHECK_LOG=""
  return 0
}

# check_tunnel NAME: policy routing, fail-closed and IPv6 of one tunnel,
# from the kernel's own answers. Compact mode prints one summary line;
# full rows + diagnostics go to CHECK_LOG.
check_tunnel() {
  local n="$1" conf="$WG_DIR/$1.conf" mk up=0 out out6 cnt ts has6=0 f1 f2 ip4 ip6 kind
  local own_log=0 now diff
  mk=$(get_mark "$conf")
  CT_NAME="$n"; CT_TABLE="${mk:-?}"; CT_UP=0; CT_HS=""; CT_IP4=""; CT_IP6=""
  CT_BAD0=$CHECK_BAD; CT_WARN0=$CHECK_WARN; CT_ISSUES=()
  if [ -z "${CHECK_LOG:-}" ]; then check_log_init; own_log=1; fi
  tunnel_has_v6 "$n" && has6=1
  kind="IPv4 only"; [ "$has6" -eq 1 ] && kind="IPv4 + IPv6"
  check_log "◆ $n  table ${mk:-?}  ·  $kind"
  if [ "$CHECK_MODE" != "compact" ]; then
    printf '%s\n' "${BLUE}◆${NC} ${PINK}$n${NC}  ${GRAY}table ${mk:-?}  ·  $kind${NC}"
  fi
  if [ -z "$mk" ]; then
    chk bad "no fwmark rule in this config"
    check_finish_tunnel "$own_log"
    return 0
  fi

  if ip link show "$n" >/dev/null 2>&1; then
    up=1; CT_UP=1; ts=$(get_handshake_ts "$n")
    if [ -z "$ts" ] || [ "$ts" = "0" ]; then
      CT_HS="never"
      chk bad "interface up, no handshake (check endpoint / keys)"
    else
      now=$(date +%s); diff=$(( now - ts )); [ "$diff" -lt 0 ] && diff=0
      if [ "$diff" -lt 60 ]; then CT_HS="${diff}s"
      elif [ "$diff" -lt 3600 ]; then CT_HS="$(( diff / 60 ))m"
      else CT_HS="$(( diff / 3600 ))h"; fi
      if [ "$diff" -gt 180 ]; then
        chk warn "interface up, stale handshake ${CT_HS} ago"
      else
        chk ok "interface up, handshake $(hs_full "$ts")"
      fi
    fi
  else
    chk warn "interface is down"
  fi

  # what does the kernel do with a packet carrying this tunnel's mark?
  out=$(ip route get 1.1.1.1 mark "$mk" 2>&1 | head -1)
  if [ "$up" -eq 1 ]; then
    if [[ "$out" =~ (^|[[:space:]])dev[[:space:]]${n}([[:space:]]|$) ]]; then chk ok "IPv4: marked traffic goes through $n"
    else chk bad "IPv4: marked traffic does NOT use $n  (${out})"; fi
  else
    if [[ "$out" =~ (^|[[:space:]])blackhole([[:space:]]|$) ]]; then chk ok "IPv4: tunnel is down and marked traffic is dropped (fail-closed)"
    else chk bad "IPv4: tunnel is down and marked traffic would LEAK  (${out})"; fi
  fi
  cnt=$(ip rule show 2>/dev/null | grep -cE "lookup ${mk}( |$)")
  if [ "$cnt" -eq 1 ]; then chk ok "IPv4 rule: one fwmark rule"
  elif [ "$cnt" -eq 0 ]; then chk bad "IPv4 rule: the fwmark rule is missing"
  else chk warn "IPv4 rule: $cnt duplicate fwmark rules (harmless, cleaned on the next restart)"; fi
  ip route show table "$mk" 2>/dev/null | grep -q blackhole \
    && chk ok "IPv4: blackhole route present" || chk warn "IPv4: no blackhole route yet (old config: type migrate)"

  if v6_enabled; then
    out6=$(ip -6 route get 2606:4700:4700::1111 mark "$mk" 2>&1 | head -1)
    if [ "$has6" -eq 1 ]; then
      if [ "$up" -eq 1 ]; then
        if [[ "$out6" =~ (^|[[:space:]])dev[[:space:]]${n}([[:space:]]|$) ]]; then chk ok "IPv6: marked traffic goes through $n"
        else chk bad "IPv6: marked traffic does NOT use $n  (${out6})"; fi
      else
        if [[ "$out6" =~ (^|[[:space:]])blackhole([[:space:]]|$) ]]; then chk ok "IPv6: tunnel is down and marked traffic is dropped"
        else chk bad "IPv6: tunnel is down and marked traffic would LEAK  (${out6})"; fi
      fi
    else
      if [[ "$out6" =~ blackhole|unreachable|prohibit ]]; then chk ok "IPv6: dropped for this IPv4-only tunnel (no leak)"
      else chk bad "IPv6: marked traffic would leave through the main table - type migrate  (${out6})"; fi
    fi
  else
    chk info "IPv6 is disabled on this server: nothing can leak"
  fi

  if [ "$up" -eq 1 ]; then
    f1=$(mktemp) || return 1; f2=$(mktemp) || { rm -f "$f1"; return 1; }
    ( curl -s --interface "$n" --max-time 6 https://ipinfo.io > "$f1" 2>/dev/null
      [ "$has6" -eq 1 ] && curl -6 -s --interface "$n" --max-time 6 https://am.i.mullvad.net/json > "$f2" 2>/dev/null ) &
    if ! simple_wait $! "Testing $n..."; then
      rm -f "$f1" "$f2"
      chk warn "cancelled"
      check_finish_tunnel "$own_log" 1
      return 1
    fi
    ip4=$(grep -oE '"ip": *"[^"]*"' "$f1" | head -1 | sed -E 's/.*: *"(.*)"/\1/')
    CT_IP4="$ip4"
    if [ -n "$ip4" ]; then chk ok "IPv4 exit: ${ip4}"; else chk bad "IPv4: no answer through the tunnel"; fi
    if [ "$has6" -eq 1 ]; then
      ip6=$(grep -oE '"ip" *: *"[^"]*"' "$f2" | head -1 | sed -E 's/.*: *"(.*)"/\1/')
      CT_IP6="$ip6"
      if [[ "$ip6" == *:* ]]; then chk ok "IPv6 exit: ${ip6}"; else chk bad "IPv6: no answer through the tunnel"; fi
    fi
    rm -f "$f1" "$f2"
  fi

  # a problem was found: full diagnostics go to the log file only
  if [ "$CHECK_BAD" -gt "$CT_BAD0" ] && [ -n "$CHECK_LOG" ]; then
    {
      echo "  details:"
      if [ "$CHECK_GLOBAL_DETAILS_DONE" -ne 1 ]; then
        echo "    --- ip rule";     ip rule show 2>&1
        echo "    --- ip -6 rule";  ip -6 rule show 2>&1
        CHECK_GLOBAL_DETAILS_DONE=1
      fi
      echo "    --- ip route show table $mk";    ip route show table "$mk" 2>&1
      echo "    --- ip -6 route show table $mk"; ip -6 route show table "$mk" 2>&1
      echo "    --- config PostUp"; grep '^PostUp' "$conf" 2>/dev/null
    } >> "$CHECK_LOG"
  fi
  check_finish_tunnel "$own_log"
  return 0
}

check_all() {
  header
  ui_title "Check" "routing, fail-closed, IPv6"
  CHECK_BAD=0; CHECK_WARN=0; CHECK_PROBLEM_LINES=()
  local conf name n=0 line prev_mode="$CHECK_MODE"
  # name column width from the longest tunnel name
  CHECK_NAME_W=18
  collect_tunnel_confs
  for conf in "${TUNNEL_CONFS[@]}"; do
    name=$(basename "$conf" .conf)
    [ "${#name}" -gt "$CHECK_NAME_W" ] && CHECK_NAME_W=${#name}
    n=$((n+1))
  done
  if [ "$n" -eq 0 ]; then
    printf '%s\n' "  ${RED}No tunnels${NC}"
    pause
    return
  fi
  check_log_init
  CHECK_MODE="compact"
  n=0
  for conf in "${TUNNEL_CONFS[@]}"; do
    name=$(basename "$conf" .conf)
    if ! check_tunnel "$name"; then
      CHECK_MODE="$prev_mode"
      echo ""
      [ -n "$CHECK_LOG" ] && printf '%s\n' "  ${GRAY}Details saved to $CHECK_LOG${NC}"
      CHECK_LOG=""
      pause
      return
    fi
    n=$((n+1))
  done
  CHECK_MODE="$prev_mode"
  echo ""
  if [ "${#CHECK_PROBLEM_LINES[@]}" -gt 0 ]; then
    for line in "${CHECK_PROBLEM_LINES[@]}"; do
      printf '%s\n' "  ${GRAY}$line${NC}"
      check_log "$line"
    done
    echo ""
  fi
  if [ "$CHECK_BAD" -eq 0 ] && [ "$CHECK_WARN" -eq 0 ]; then
    printf '%s\n' "  ${GREEN}✓ Everything checks out${NC}"
    check_log "✓ Everything checks out"
  elif [ "$CHECK_BAD" -eq 0 ]; then
    printf '%s\n' "  ${YELLOW}! ${CHECK_WARN} warning(s) found${NC}"
    check_log "! ${CHECK_WARN} warning(s) found"
  else
    printf '%s\n' "  ${RED}✗ ${CHECK_BAD} problem(s) found${NC}"
    check_log "✗ ${CHECK_BAD} problem(s) found"
  fi
  [ -n "$CHECK_LOG" ] && printf '%s\n' "  ${GRAY}Details saved to $CHECK_LOG${NC}"
  CHECK_LOG=""
  pause
}

system_menu() {
  local choice wgv
  while true; do
    header
    ui_title "System"
    wgv=$(wg --version 2>/dev/null | awk '{print $2}'); wgv=${wgv:-"not installed"}
    stat_row "WireGuard" "$wgv"
    stat_row "Kernel" "$(uname -r)"
    stat_row "IP forward" "$(sysctl -n net.ipv4.ip_forward 2>/dev/null || echo '?')"
    ui_sep
    ui_cmd 1 "install" "Base install (WireGuard)"
    ui_cmd 2 "migrate" "Update old tunnel configs (fail-closed, IPv6)"
    ui_cmd 3 "check"   "Test routing, IPv6 and fail-closed of every tunnel"
    echo ""
    read_choice choice 3 install migrate check
    case "$choice" in
      1|install) ensure_base ;;
      2|migrate) migrate_configs ;;
      3|check) check_all ;;
      0|"") return ;;
    esac
  done
}

# ==================================================
# 19) WEB PANEL (port 7788)
# The panel is a single Python 3 file (stdlib only), embedded below as
# gzip+base64 so this script stays fully self-contained: menu 7 installs
# it to /usr/local/bin/wgm-panel and runs it as the wgm-panel systemd
# service. It manages the same /etc/wireguard/*.conf files as this CLI.
# ==================================================
PANEL_BIN="/usr/local/bin/wgm-panel"
PANEL_UNIT="/etc/systemd/system/wgm-panel.service"
PANEL_PORT=7788

panel_installed() { [ -x "$PANEL_BIN" ]; }
panel_running()   { systemctl is-active --quiet wgm-panel 2>/dev/null; }

# panel_write_binary: decode the embedded panel to $PANEL_BIN (atomic-ish:
# decode to a temp file, syntax-check it, then move it into place)
panel_write_binary() {
  local tmp
  tmp=$(mktemp "$(dirname "$PANEL_BIN")/.wgm-panel-XXXXXX") || return 1
  ( set -o pipefail; base64 -d <<'WGM_PANEL_B64' | gunzip > "$tmp" 2>/dev/null )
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
OuN+X9wH4yQOb0A4J00yzJj/C3qG+HO8pQUA
WGM_PANEL_B64
  local rc=$?
  if [ $rc -ne 0 ] || [ ! -s "$tmp" ]; then rm -f "$tmp"; return 1; fi
  python3 -c 'import sys; compile(open(sys.argv[1]).read(), sys.argv[1], "exec")' "$tmp" 2>/dev/null \
    || { rm -f "$tmp"; return 1; }
  chmod 755 "$tmp" || { rm -f "$tmp"; return 1; }
  mv -f "$tmp" "$PANEL_BIN" || { rm -f "$tmp"; return 1; }
  [ -x "$PANEL_BIN" ]
}

_panel_install_impl() {
  header
  ui_title "Web Panel" "install"
  local existed=0 rc
  { panel_installed || [ -f "$WG_DIR/.wgm-panel.json" ]; } && existed=1

  if ! command -v python3 >/dev/null 2>&1; then
    printf '%s\n' "  ${YELLOW}! python3 is not installed - installing it${NC}"
    echo ""
    bg "Updating packages..." env DEBIAN_FRONTEND=noninteractive apt update -qq
    bg "Installing python3..." env DEBIAN_FRONTEND=noninteractive apt install -y python3
    if ! command -v python3 >/dev/null 2>&1; then
      echo ""
      result_err "Python3 Could Not Be Installed."
      printf '%s\n' "  ${GRAY}Run: apt update && apt install -y python3  (to see the error)${NC}"
      pause; return
    fi
    echo ""
  fi

  bg "Installing web panel..." panel_write_binary
  rc=$?
  if [ $rc -ne 0 ]; then
    echo ""
    result_err "Panel Install Failed."
    pause; return
  fi
  mkdir -p "$WG_DIR" || { result_err "Panel Install Failed."; pause; return; }

  echo ""
  # create the panel config first so the URL + login code print here
  # (on a re-run this shows the existing URL; the code itself is only hashed)
  ui_title "Panel Access"
  "$PANEL_BIN" --show || { result_err "Panel Install Failed."; pause; return; }
  echo ""

  if ! panel_write_unit; then result_err "Panel Unit Failed."; pause; return; fi
  systemctl enable wgm-panel >/dev/null 2>&1 || { result_err "Panel Enable Failed."; pause; return; }
  panel_info_load
  bg "Starting web panel..." systemctl restart wgm-panel
  rc=$?
  panel_ufw_allow "$PANEL_PORT" || printf '  %s! UFW rule could not be added for port %s%s\n' "$YELLOW" "$PANEL_PORT" "$NC"
  [ $rc -ne 0 ] && printf '  %s! panel service restart reported an error%s\n' "$YELLOW" "$NC"
  sleep 1
  echo ""
  if panel_running; then
    if [ "$existed" -eq 1 ]; then result_ok "Panel Updated."; else result_ok "Panel Installed."; fi
  else
    result_err "Panel Failed To Start."
    printf '%s\n' "  ${GRAY}Check: journalctl -u wgm-panel -n 50${NC}"
  fi
  pause
}

# panel_auto_update: hidden `--panel-auto-update` entry, run by the
# installer after re-running this script. If the panel is already
# installed, swap in the embedded panel binary + unit and restart the
# service (only if it was running - a stopped panel stays stopped).
# The panel config is never touched, so secret path, login code,
# port and certificate settings all keep working. No panel installed = nothing to do.
panel_auto_update() {
  panel_installed || return 0
  local was_running=0
  panel_running && was_running=1
  if ! panel_write_binary; then
    result_err "Panel Update Failed."
    return 1
  fi
  if ! panel_write_unit; then
    result_err "Panel Update Failed (unit)."
    return 1
  fi
  if [ "$was_running" -eq 1 ]; then
    systemctl restart wgm-panel >/dev/null 2>&1 || { result_err "Panel Failed To Start."; return 1; }
    sleep 1
    if ! panel_running; then
      result_err "Panel Failed To Start."
      printf '%s\n' "  ${GRAY}Check: journalctl -u wgm-panel -n 50${NC}"
      return 1
    fi
  fi
  result_ok "Panel Updated."
}

# panel_info_load: PI_URL/PI_PORT/PI_PATH/PI_CODE/PI_TLS
panel_info_load() {
  PI_URL=""; PI_PORT=7788; PI_PATH=""; PI_CODE=""; PI_TLS=0
  panel_installed || return 1
  local json
  json=$("$PANEL_BIN" --info-json 2>/dev/null)
  if [ -n "$json" ] && command -v python3 >/dev/null 2>&1; then
    eval "$(printf '%s' "$json" | python3 -c '
import json,shlex,sys
try: d=json.load(sys.stdin)
except Exception: d={}
def q(k,v): print("%s=%s" % (k, shlex.quote(str(v if v is not None else ""))))
q("PI_URL", d.get("url","")); q("PI_PORT", d.get("port",7788))
q("PI_PATH", d.get("secret_path","")); q("PI_CODE", d.get("code") or "")
q("PI_TLS", 1 if d.get("tls_enabled") else 0)
' 2>/dev/null)"
  else
    PI_URL=$("$PANEL_BIN" --show 2>/dev/null | grep -oE 'https?://[^ ]+' | head -1)
  fi
  PANEL_PORT="${PI_PORT:-7788}"
}

panel_write_unit() {
  cat > "$PANEL_UNIT" <<'UNIT_EOF' || return 1
[Unit]
Description=Outbound Web Panel
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/wgm-panel
Restart=on-failure
RestartSec=3
User=root

[Install]
WantedBy=multi-user.target
UNIT_EOF
  chmod 644 "$PANEL_UNIT" || return 1
  systemctl daemon-reload >/dev/null 2>&1 || return 1
  return 0
}

panel_restart_service() {
  if ! panel_write_unit; then result_err "Panel Unit Failed."; return 1; fi
  systemctl enable wgm-panel >/dev/null 2>&1 || { result_err "Panel Enable Failed."; return 1; }
  bg "Restarting web panel..." systemctl restart wgm-panel
  local rc=$?
  sleep 1
  panel_info_load
  if [ $rc -eq 0 ] && panel_running; then
    result_ok "${1:-Panel Restarted.}"
    return 0
  fi
  result_err "Panel Is Not Running."
  return 1
}

panel_ufw_allow() {
  valid_port "$1" || return 1
  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
    ufw allow "$1/tcp" >/dev/null 2>&1 || return 1
  fi
  return 0
}
# panel_ufw_delete PORT: remove a previously allowed panel rule
panel_ufw_delete() {
  valid_port "$1" || return 1
  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
    ufw delete allow "$1/tcp" >/dev/null 2>&1 || return 1
  fi
  return 0
}

panel_menu() {
  local choice val
  while true; do
    header
    panel_info_load
    BP_LABW=18
    ui_title "Web Panel"
    if panel_installed && panel_running; then
      stat_row "Status" "● Running" "$LIGHT"
    elif panel_installed; then
      stat_row "Status" "○ Stopped" "$RED"
    else
      stat_row "Status" "○ Not Installed" "$RED"
    fi
    if panel_installed; then
      stat_row "Web Panel" "${PI_URL:-unknown}" "$WHITE"
      if [ -n "$PI_CODE" ]; then
        stat_row "Login Code" "$PI_CODE" "$RED"
      else
        stat_row "Login Code" "(reset to show)" "$GRAY"
      fi
    fi
    echo ""
    local panel_max=6
    if panel_installed; then
      ui_item 1 "Panel Port"     "now $PI_PORT"
      ui_item 2 "New Login Code" "random 8 digits"
      ui_item 3 "Panel Path"     "served under /$PI_PATH/"
      ui_item 4 "Certificate"    "$([ "$PI_TLS" = 1 ] && echo 'self-signed HTTPS on' || echo 'plain HTTP — no certificate')"
      ui_item 5 "Restart Panel"  "starts it when stopped"
      ui_item 6 "Stop Panel"     "disable the web UI"
    else
      panel_max=1
      ui_item 1 "Install Panel"  "install the web panel"
    fi
    echo ""
    read_choice choice "$panel_max" port reset code path cert certificate tls restart stop
    case "$choice" in
      0|"") return ;;
    esac
    if ! panel_installed; then
      if [ "$choice" = "1" ]; then panel_install; continue; fi
      echo ""
      result_err "Panel Not Installed."
      pause; continue
    fi
    case "$choice" in
      1|port)
        echo ""
        local old_port="$PI_PORT"
        if ! prompt_read val "  ${WHITE}New panel port (now $PI_PORT):${NC} "; then pause; continue; fi
        if valid_port "$val"; then
          if "$PANEL_BIN" --set-port "$val" >/dev/null 2>&1; then
            panel_ufw_allow "$val" || printf '  %s! UFW rule could not be added for port %s%s\n' "$YELLOW" "$val" "$NC"
            if panel_restart_service "Panel Port Changed."; then
              if [ "$old_port" != "$val" ]; then
                panel_ufw_delete "$old_port" || printf '  %s! old UFW rule for port %s could not be removed%s\n' "$YELLOW" "$old_port" "$NC"
              fi
            fi
          else result_err "Panel Port Failed."; fi
        else result_err "Bad Port."; fi
        pause ;;
      2|reset|code)
        echo ""
        if bp_confirm "Reset the login code? The old code stops working"; then
          echo ""
          if "$PANEL_BIN" --reset-code >/dev/null 2>&1; then
            panel_restart_service "Login Code Reset."
            panel_info_load
            [ -n "$PI_CODE" ] && printf '  %s%-12s%s%s%s%s\n' "$GRAY" "Login Code" "$NC" "$RED" "$PI_CODE" "$NC"
          else result_err "Login Code Reset Failed."; fi
        fi
        pause ;;
      3|path)
        echo ""
        if ! prompt_read val "  ${WHITE}New secret path (8-64 letters/numbers/-/_):${NC} "; then pause; continue; fi
        if [ -n "$val" ]; then
          if "$PANEL_BIN" --set-path "$val" >/dev/null 2>&1; then panel_restart_service "Panel Path Changed."
          else result_err "Bad Panel Path."; fi
        fi
        pause ;;
      4|cert|certificate|tls)
        echo ""
        if [ "$PI_TLS" = "1" ]; then
          printf '%s\n' "  ${GRAY}Certificate${NC}  ${GREEN}self-signed HTTPS on${NC}"
          printf '%s\n' "  ${GRAY}Browsers warn because it is self-signed.${NC}"
          echo ""
          if bp_confirm "Disable certificate (back to plain HTTP)?"; then
            if "$PANEL_BIN" --disable-tls >/dev/null 2>&1; then panel_restart_service "Certificate Disabled."
            else result_err "Certificate Failed."; fi
          fi
        else
          printf '%s\n' "  ${GRAY}Certificate${NC}  plain HTTP — no certificate"
          echo ""
          if bp_confirm "Enable self-signed HTTPS?"; then
            if "$PANEL_BIN" --enable-tls >/dev/null 2>&1; then panel_restart_service "Certificate Enabled."
            else result_err "Certificate Failed."; fi
          fi
        fi
        pause ;;
      5|restart) echo ""; panel_restart_service; pause ;;
      6|stop)
        echo ""; bg "Stopping web panel..." systemctl disable --now wgm-panel
        if panel_running; then
          result_err "Panel Stop Failed."
        else
          panel_ufw_delete "$PI_PORT" || printf '  %s! UFW rule for port %s could not be removed%s\n' "$YELLOW" "$PI_PORT" "$NC"
          result_ok "Panel Stopped."
        fi
        pause ;;
    esac
  done
}

# ==================================================
# MAIN MENU
# ==================================================
# ==================================================
# UPDATE (GitHub)
# Check api.github.com/repos/<repo>/releases/latest,
# "Already up to date" when current, else download + reinstall.
# ==================================================
UPDATE_CONF="${OUTBOUND_UPDATE_CONF:-$WG_DIR/.outbound-update.conf}"
UPDATE_BACKUP_DIR="${OUTBOUND_BACKUP_DIR:-/root}"

_update_repo() {
  local r=""
  [ -f "$UPDATE_CONF" ] && r=$(sed -n 's/^REPO=//p' "$UPDATE_CONF" | head -1)
  [ -n "$r" ] || r="HiccupRYU/Outbound"
  r="${r#https://github.com/}"; r="${r#http://github.com/}"; r="${r%.git}"; r="${r%/}"
  printf '%s' "$r"
}

_update_step() { printf '  %s[%s]%s %s%s%s\n' "$BLUE" "$1" "$NC" "$LIGHT" "$2" "$NC"; }

# _ver_newer A B : true if A > B (dotted numeric)
_ver_newer() {
  [ "$1" = "$2" ] && return 1
  [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]
}

# _github_url_ok URL: https on a GitHub host only
_github_url_ok() {
  case "$1" in
    https://github.com/*|https://api.github.com/*|    https://raw.githubusercontent.com/*|    https://objects.githubusercontent.com/*|    https://*.githubusercontent.com/*) return 0 ;;
    *) return 1 ;;
  esac
}

_update_menu_impl() {
  header
  ui_title "Update" "Latest Version From GitHub"
  local repo; repo=$(_update_repo)
  if [ -z "$repo" ]; then
    printf '  %sNo GitHub repository set yet.%s\n' "$GRAY" "$NC"
    printf '  %sEnter owner/repo or the full GitHub URL:%s\n' "$GRAY" "$NC"
    local inp=""
    prompt_read inp "  ${WHITE}Repo:${NC} " || return
    inp="${inp#https://github.com/}"; inp="${inp#http://github.com/}"; inp="${inp%.git}"; inp="${inp%/}"
    if ! printf '%s' "$inp" | grep -qE '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'; then
      result_err "Bad Repository."
      pause; return
    fi
    mkdir -p "$(dirname "$UPDATE_CONF")" || { result_err "Could Not Save Repository."; pause; return; }
    printf 'REPO=%s\n' "$inp" > "$UPDATE_CONF" || { result_err "Could Not Save Repository."; pause; return; }
    chmod 600 "$UPDATE_CONF" || { result_err "Could Not Save Repository."; pause; return; }
    repo="$inp"
    result_ok "Repository Saved."
    echo ""
  fi
  if ! printf '%s' "$repo" | grep -qE '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'; then
    result_err "Bad Repository In $UPDATE_CONF."
    pause; return
  fi
  printf '  %sRepository%s  %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$repo" "$NC"
  printf '  %sCurrent%s     %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$OUTBOUND_VERSION" "$NC"
  echo ""
  command -v curl >/dev/null 2>&1 || { result_err "curl Is Required For Update."; pause; return; }

  _update_step "1/6" "Checking GitHub for the latest version..."
  local api="https://api.github.com/repos/$repo/releases/latest"
  local json latest="" asset="" checksum_asset=""
  json=$(curl -fsSL --proto '=https' --proto-redir '=https' --max-time 20 \
    -H 'Accept: application/vnd.github+json' "$api" 2>/dev/null)
  if [ -z "$json" ]; then
    result_err "Update Check Failed. Check the repository and connection."
    pause; return
  fi
  latest=$(printf '%s' "$json" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"v\{0,1\}\([^"]*\)".*/\1/p' | head -1)
  asset=$(printf '%s' "$json" | grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*wg-manager-with-panel\.sh"' | sed 's/.*"\([^"]*\)"$/\1/' | head -1)
  checksum_asset=$(printf '%s' "$json" | grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*\(wg-manager-with-panel\.sh\.sha256\|SHA256SUMS[^"]*\)"' | sed 's/.*"\([^"]*\)"$/\1/' | head -1)
  if [ -z "$latest" ] || ! printf '%s' "$latest" | grep -qE '^[0-9]+(\.[0-9]+)*$'; then
    result_err "Update Check Failed (no valid release tag)."
    pause; return
  fi
  printf '  %sLatest%s      %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$latest" "$NC"
  if ! _ver_newer "$latest" "$OUTBOUND_VERSION"; then
    result_ok "Already up to date."
    pause; return
  fi
  # no silent release -> main-branch fallback: ask, or fail
  local source="release asset"
  if [ -z "$asset" ]; then
    printf '  %s! The latest release has no wg-manager-with-panel.sh asset.%s\n' "$YELLOW" "$NC"
    if ! bp_confirm "Download the unreleased main-branch script instead?"; then
      result_err "Update Cancelled (no release asset)."
      pause; return
    fi
    asset="https://raw.githubusercontent.com/$repo/main/wg-manager-with-panel.sh"
    source="main branch (unreleased)"
    checksum_asset=""
  fi
  if ! _github_url_ok "$asset"; then
    printf '  %s✗ Refused download URL (not a GitHub host): %s%s\n' "$RED" "$asset" "$NC"
    pause; return
  fi
  if [ -n "$checksum_asset" ] && ! _github_url_ok "$checksum_asset"; then
    printf '  %s✗ Refused checksum URL (not a GitHub host): %s%s\n' "$RED" "$checksum_asset" "$NC"
    pause; return
  fi
  printf '  %sSource%s      %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$source" "$NC"
  printf '  %sURL%s         %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$asset" "$NC"
  echo ""
  # explicit confirm BEFORE download (and again before execution below)
  if ! bp_confirm "Download Outbound $latest from GitHub?"; then
    result_ok "Update Cancelled."
    pause; return
  fi

  # remember what is running so it can be restored after reinstall
  local panel_was=0 c name
  local -A was_up=() was_en=()
  systemctl is-active --quiet wgm-panel 2>/dev/null && panel_was=1
  collect_tunnel_confs
  for c in "${TUNNEL_CONFS[@]}"; do
    name=$(basename "$c" .conf)
    tunnel_state "$name"
    was_up["$name"]="$TS_UP"; was_en["$name"]="$TS_ENABLED"
  done

  _update_step "2/6" "Backing up full state (tunnels, panel cert/key/history/audit, watchdog, sysctl, update repo)..."
  local backup
  backup=$(unique_file "$UPDATE_BACKUP_DIR" "outbound-backup-before-update-" ".tar.gz") \
    || { result_err "Backup Failed. Update stopped."; pause; return; }
  if ! make_state_backup "$backup"; then
    result_err "Backup Failed. Update stopped."
    pause; return
  fi
  # verify the backup actually restores: extract + compare a sample
  local vdir; vdir=$(mktemp -d) || { result_err "Backup Verify Failed. Update stopped."; pause; return; }
  if ! extract_validated_archive "$backup" "$vdir"; then
    rm -rf "$vdir"
    result_err "Backup Verify Failed. Update stopped."
    pause; return
  fi
  rm -rf "$vdir"
  printf '  %sBackup:%s %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$backup" "$NC"

  _update_step "3/6" "Downloading Outbound $latest..."
  local tmp; tmp=$(mktemp /tmp/outbound-update-XXXXXX.sh) || { pause; return; }
  if ! curl -fsSL --proto '=https' --proto-redir '=https' --max-time 120 -o "$tmp" "$asset" || [ ! -s "$tmp" ]; then
    rm -f "$tmp"; result_err "Download Failed."
    printf '  %sBackup kept:%s %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$backup" "$NC"
    pause; return
  fi

  _update_step "4/6" "Verifying the downloaded script..."
  local dl_version
  dl_version=$(grep -m1 -oE '^OUTBOUND_VERSION="[^"]+"' "$tmp" 2>/dev/null | sed -E 's/.*"([^"]+)"/\1/')
  if ! bash -n "$tmp" 2>/dev/null || [ "$dl_version" != "$latest" ]; then
    rm -f "$tmp"
    printf '  %s✗ Downloaded version (%s) does not match latest (%s), or script is invalid%s\n' \
      "$RED" "${dl_version:-unknown}" "$latest" "$NC"
    printf '  %sBackup kept:%s %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$backup" "$NC"
    pause; return
  fi
  if [ -n "$checksum_asset" ]; then
    local sumfile want got
    sumfile=$(mktemp) || { rm -f "$tmp"; pause; return; }
    if ! curl -fsSL --proto '=https' --proto-redir '=https' --max-time 60 -o "$sumfile" "$checksum_asset"; then
      rm -f "$tmp" "$sumfile"; result_err "Checksum Download Failed."
      pause; return
    fi
    want=$(grep -oiE '^[0-9a-f]{64}' "$sumfile" | head -1 | tr 'A-F' 'a-f')
    if [ -z "$want" ]; then
      want=$(grep -i 'wg-manager-with-panel\.sh' "$sumfile" | grep -oiE '[0-9a-f]{64}' | head -1 | tr 'A-F' 'a-f')
    fi
    rm -f "$sumfile"
    got=$(sha256sum "$tmp" 2>/dev/null | awk '{print $1}')
    if [ -z "$want" ] || [ "$got" != "$want" ]; then
      rm -f "$tmp"; result_err "Checksum Mismatch. Update stopped."
      printf '  %sBackup kept:%s %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$backup" "$NC"
      pause; return
    fi
    printf '  %s✓ SHA-256 checksum verified%s\n' "$GREEN" "$NC"
  fi
  echo ""
  if ! bp_confirm "Install and run Outbound $latest now?"; then
    rm -f "$tmp"
    result_ok "Update Cancelled (nothing installed)."
    printf '  %sBackup kept:%s %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$backup" "$NC"
    pause; return
  fi

  _update_step "5/6" "Reinstalling (panel auto-updates, settings kept)..."
  local install_rc=0
  bash "$tmp" || install_rc=$?
  rm -f "$tmp"

  _update_step "6/6" "Restoring missing/changed settings and restarting services..."
  # only files that are missing or changed are put back (on success
  # AND on install failure); untouched files are left alone
  local rdir rc=0 rel dest_mode dest mode
  rdir=$(mktemp -d) || rdir=""
  if [ -n "$rdir" ] && extract_validated_archive "$backup" "$rdir"; then
    while IFS=$'\t' read -r _typ _sz rel; do
      [ "$_typ" = "f" ] || continue
      case "$rel" in manifest/*) continue ;; esac
      dest_mode=$(state_rel_dest "$rel") || continue
      dest="${dest_mode% *}"; mode="${dest_mode##* }"
      if [ ! -f "$dest" ] || ! cmp -s "$rdir/$rel" "$dest"; then
        install_state_file "$rdir/$rel" "$dest" "$mode" || rc=1
      fi
    done < "$rdir/.listing"
  else
    rc=1
  fi
  [ -n "$rdir" ] && rm -rf "$rdir"
  systemctl daemon-reload >/dev/null 2>&1 || true
  for name in "${!was_up[@]}"; do
    if [ -f "$WG_DIR/$name.conf" ]; then
      restore_tunnel_state "$name" "${was_up[$name]}" "${was_en[$name]}" || rc=1
    fi
  done
  if [ "$panel_was" = "1" ]; then
    systemctl restart wgm-panel >/dev/null 2>&1 || rc=1
    sleep 1
    panel_running || rc=1
  fi
  echo ""
  if [ $install_rc -ne 0 ]; then
    result_err "Install Failed (settings restored from backup)."
    printf '  %sBackup:%s %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$backup" "$NC"
  elif [ $rc -ne 0 ]; then
    result_err "Updated To $latest, But Restore/Restart Had Errors."
    printf '  %sBackup:%s %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$backup" "$NC"
  else
    result_ok "Updated To $latest."
    printf '  %sBackup:%s %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$backup" "$NC"
  fi
  pause
}

# uninstall_all : complete clean removal of Outbound itself.
# Removes CLI + web panel + watchdog + panel data + marker/cache files.
# Tunnel configs in $WG_DIR are kept unless the user says otherwise;
# the WireGuard package is never removed.
_uninstall_all_impl() {
  header
  ui_title "Uninstall Outbound"
  printf '  %sRemoves: the CLI, web panel, watchdog, panel data, update config and caches.%s\n' "$LIGHT" "$NC"
  printf '  %sKept: the WireGuard package; tunnel configs and /root backups unless you choose otherwise below.%s\n' "$GRAY" "$NC"
  echo ""
  if ! bp_confirm "Are You Sure"; then
    return
  fi
  local rm_configs=0 rm_sysctl=0 ans="" c name rc=0
  prompt_read ans "  ${WHITE}Also remove tunnel configs in $WG_DIR?${NC} ${GRAY}(y/N)${NC}${WHITE}: ${NC}" || return
  [[ "$ans" =~ ^[Yy]$ ]] && rm_configs=1
  prompt_read ans "  ${WHITE}Also remove BBR/sysctl tuning files (99-bbr.conf, 99-network-tuning.conf)?${NC} ${GRAY}(y/N)${NC}${WHITE}: ${NC}" || return
  [[ "$ans" =~ ^[Yy]$ ]] && rm_sysctl=1
  echo ""
  # checked backup before removing configs
  if [ "$rm_configs" = "1" ]; then
    local backup
    backup=$(unique_file /root "wg-backup-before-uninstall-" ".tar.gz") \
      || { result_err "Backup Failed. Uninstall stopped."; pause; return; }
    if ! make_state_backup "$backup"; then
      result_err "Backup Failed. Uninstall stopped."
      pause; return
    fi
    printf '  %sBackup: %s (kept)%s\n' "$GRAY" "$backup" "$NC"
  fi
  # panel port for the UFW rule (before its config is deleted)
  panel_info_load 2>/dev/null || true
  local panel_port="${PI_PORT:-7788}"
  systemctl disable --now wgm-panel >/dev/null 2>&1 || true
  systemctl disable --now wg-watchdog.timer >/dev/null 2>&1 || true
  systemctl stop wg-watchdog.service >/dev/null 2>&1 || true
  panel_ufw_delete "$panel_port" || printf '  %s! UFW rule for port %s could not be removed%s\n' "$YELLOW" "$panel_port" "$NC"
  if [ "$panel_port" != "7788" ]; then panel_ufw_delete 7788 >/dev/null 2>&1 || true; fi

  if [ "$rm_configs" = "1" ]; then
    collect_tunnel_confs
    for c in "${TUNNEL_CONFS[@]}"; do
      name=$(basename "$c" .conf)
      systemctl disable --now "wg-quick@$name" >/dev/null 2>&1 || true
      wg-quick down "$name" >/dev/null 2>&1 || true
      local mk; mk=$(get_mark "$c")
      [ -n "$mk" ] && { clear_mark_rules "$mk" || true; }
    done
    rm -f "$WG_DIR"/*.conf "$WG_DIR"/*.conf.bak.* || rc=1
    printf '  %sTunnel configs removed %s(%s)%s\n' "$LIGHT" "$GRAY" "$WG_DIR" "$NC"
  else
    printf '  %sTunnel configs kept %s(%s)%s\n' "$LIGHT" "$GRAY" "$WG_DIR" "$NC"
  fi

  rm -f "$PANEL_UNIT" "$PANEL_BIN" "$PANEL_BIN.tmp" /usr/local/bin/.wgm-panel-* || rc=1
  rm -f "$WG_DIR/.wgm-panel.json" "$WG_DIR/.wgm-panel-history.db" \
        "$WG_DIR/.wgm-panel-audit.log" "$WG_DIR/.ip-info-cache" \
        "$WG_DIR/.wgm-panel-cert.pem" "$WG_DIR/.wgm-panel-key.pem" || rc=1
  printf '  %sWeb panel removed %s(service, binary, login config, history, audit, certificate, UFW rule)%s\n' "$LIGHT" "$GRAY" "$NC"

  rm -f /etc/systemd/system/wg-watchdog.service \
        /etc/systemd/system/wg-watchdog.timer \
        /usr/local/bin/wg-watchdog.sh /var/log/wg-watchdog.log || rc=1
  printf '  %sWatchdog removed %s(timer, service, script, log)%s\n' "$LIGHT" "$GRAY" "$NC"

  systemctl daemon-reload >/dev/null 2>&1 || rc=1
  systemctl reset-failed wgm-panel wg-watchdog.service wg-watchdog.timer >/dev/null 2>&1 || true

  rm -f "$IP_CACHE" "${IP_CACHE}.fail" "$IP_FILE" "$WG_DIR/.outbound-update.conf" \
        "$WG_DIR"/.wgm-theme* "$HOME"/.wgm-theme* \
        /root/.wgm-theme* /tmp/.wgm-* "$WG_DIR/.wgm.lock" \
        /root/wgm-check-*.log /tmp/wgm-check-*.log || rc=1
  rm -rf "$ADD_DIR" "$REPLACE_DIR" || rc=1
  printf '  %sMarker / cache / update-config files removed %s(incl. upload folders, check logs)%s\n' "$LIGHT" "$GRAY" "$NC"

  if [ "$rm_sysctl" = "1" ]; then
    rm -f /etc/sysctl.d/99-bbr.conf /etc/sysctl.d/99-network-tuning.conf || rc=1
    if [ -f /etc/modules-load.d/modules.conf ]; then
      sed -i '/^tcp_bbr$/d' /etc/modules-load.d/modules.conf 2>/dev/null || rc=1
    fi
    sysctl --system >/dev/null 2>&1 || true
    printf '  %sBBR/sysctl tuning files removed%s\n' "$LIGHT" "$NC"
  else
    printf '  %sBBR/sysctl tuning files kept%s\n' "$LIGHT" "$NC"
  fi

  rm -f /usr/local/bin/wgm /usr/local/bin/outbound /usr/local/bin/wg-manager \
        /usr/local/bin/wg-manager.bak /usr/local/bin/wg-manager.new || rc=1
  printf '  %sOutbound CLI removed %s(/usr/local/bin/wgm)%s\n' "$LIGHT" "$GRAY" "$NC"
  echo ""
  if [ $rc -ne 0 ]; then
    printf '  %s! Some files could not be removed - check the paths above.%s\n' "$YELLOW" "$NC"
  fi
  printf '  %sWireGuard itself was not removed. Backups in /root were kept.%s\n' "$GRAY" "$NC"
  printf '%sGoodbye!%s\n\n' "$LIGHT" "$NC"
  exit 0
}

main_menu() {
  while true; do
    header_full
    ui_item 1 "Setup"      "one, bulk or best-pick"
    ui_item 2 "Manage"     "tunnels, status, health, tests"
    ui_item 3 "Outbounds"  "Xray JSON for every tunnel"
    ui_item 4 "Backup & Restore" "tunnels + settings in one file"
    ui_item 5 "Watchdog"   "auto-reconnect stale tunnels"
    ui_item 6 "Optimize"   "BBR, buffers, limits"
    ui_item 7 "Web Panel"  "link, login code, port"
    ui_item 8 "System"     "install, migrate, check"
    ui_item 9 "Update"     "latest version from GitHub"
    ui_item 10 "Uninstall" "remove everything" "$RED" "$RED"
    ui_item 0 "Exit"       ""
    echo ""
    _choice_loop choice 10 0 "$(menu_prompt main)" setup manage outbounds backup watchdog optimize webpanel system update check migrate exit q

    case $choice in
      1|setup) add_tunnel ;;
      2|manage) manage_menu ;;
      3|outbounds) show_outbounds ;;
      4|backup) backup_menu ;;
      5|watchdog) watchdog_menu ;;
      6|optimize) optimize_menu ;;
      7|webpanel) panel_menu ;;
      8|system) system_menu ;;
      9|update) update_menu ;;
      10) uninstall_all ;;
      migrate) migrate_configs ;;
      check) check_all ;;
      0|q|exit)
        printf '%sGoodbye!%s\n\n' "$LIGHT" "$NC"
        exit 0
        ;;
    esac
  done
}

# ---- flock wrappers: mutating operations run under wgm_lock ---------
# (table allocation in add/import is therefore atomic vs other CLIs;
# the watchdog takes the same lock non-blocking and skips if held)
add_tunnel() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _add_tunnel_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
import_folder() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _import_folder_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
auto_pick_best() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _auto_pick_best_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
rename_tunnel() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _rename_tunnel_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
replace_tunnel() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _replace_tunnel_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
remove_tunnel() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _remove_tunnel_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
remove_all() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _remove_all_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
migrate_configs() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _migrate_configs_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
restore_backup() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _restore_backup_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
backup_export() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _backup_export_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
install_watchdog() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _install_watchdog_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
uninstall_watchdog() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _uninstall_watchdog_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
panel_install() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _panel_install_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
update_menu() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _update_menu_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
uninstall_all() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _uninstall_all_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
enable_bbr() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _enable_bbr_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
apply_sysctl_tuning() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _apply_sysctl_tuning_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
toggle_tunnel() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _toggle_tunnel_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}
ensure_base() {
  wgm_lock || { result_err "Could Not Lock (another operation running?)."; pause; return 1; }
  _ensure_base_impl "$@"
  local _rc=$?
  wgm_unlock
  return $_rc
}

# ==================================================
# ENTRY
# ==================================================
usage() {
  printf 'Usage: %s [--panel-auto-update]\n' "$(basename "$0")"
  printf '  (no arguments)        open the Outbound menu\n'
  printf '  --panel-auto-update   update an installed web panel (installer use)\n'
}
if [ "$EUID" -ne 0 ]; then
  printf '%sRun with sudo%s\n' "$RED" "$NC"
  exit 1
fi
case "${1:-}" in
  "") ;;
  --panel-auto-update)
    if [ "$#" -ne 1 ]; then usage >&2; exit 2; fi
    panel_auto_update
    exit $? ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac
# private keys live in these files: owner only
mkdir -p "$WG_DIR" "$ADD_DIR" "$IMPORT_DIR" "$REPLACE_DIR" || { printf 'Could not create %s\n' "$WG_DIR" >&2; exit 1; }
chmod 700 "$WG_DIR" 2>/dev/null || true
local_confs=("$WG_DIR"/*.conf)
if [ "${#local_confs[@]}" -gt 0 ]; then chmod 600 "${local_confs[@]}" 2>/dev/null || true; fi
unset local_confs
if ! command -v wg >/dev/null 2>&1; then
  clear
  echo ""
  printf '%s! WireGuard not installed. Running base install...%s\n' "$YELLOW" "$NC"
  echo ""
  sleep 1
  ensure_base
fi

main_menu
MAIN_EOF
then
  echo "✗ Could not write /usr/local/bin/wg-manager.new - the installed manager was NOT changed"
  sudo rm -f /usr/local/bin/wg-manager.new 2>/dev/null
  exit 1
fi

# install only if the new file is valid bash; keep the previous version as a backup
if sudo bash -n /usr/local/bin/wg-manager.new; then
  if [ -f /usr/local/bin/wg-manager ] && ! sudo cp -p /usr/local/bin/wg-manager /usr/local/bin/wg-manager.bak; then
    echo "✗ Could not back up the current manager - NOT changed"
    sudo rm -f /usr/local/bin/wg-manager.new
    exit 1
  fi
  if ! sudo chmod +x /usr/local/bin/wg-manager.new; then
    echo "✗ Could not make the new manager executable - NOT changed"
    sudo rm -f /usr/local/bin/wg-manager.new
    exit 1
  fi
  if ! sudo mv -f /usr/local/bin/wg-manager.new /usr/local/bin/wg-manager; then
    echo "✗ Could not install the new manager"
    sudo rm -f /usr/local/bin/wg-manager.new
    exit 1
  fi
  if ! sudo ln -sf /usr/local/bin/wg-manager /usr/local/bin/wgm || \
     ! sudo ln -sf /usr/local/bin/wg-manager /usr/local/bin/outbound; then
    echo "✗ Manager installed, but creating the wgm/outbound links failed"
    exit 1
  fi
  # panel already installed? update its binary too (config/code/path kept)
  if [ -x /usr/local/bin/wgm-panel ]; then
    sudo /usr/local/bin/wg-manager --panel-auto-update \
      || echo "✗ Panel auto-update failed - the CLI was still installed"
  fi
  printf "\033[1m\033[37mInstalled. Run: sudo outbound\033[0m\n"
else
  sudo rm -f /usr/local/bin/wg-manager.new
  echo "✗ Syntax error - the installed manager was NOT changed"
  exit 1
fi
