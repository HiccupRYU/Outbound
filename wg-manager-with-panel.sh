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

OUTBOUND_VERSION="2.0.2"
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
6oz7fXEfjJM4vAHhnDTJMGP+L5kAGbW8pQUA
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
# Check api.github.com/repos/<repo>/releases/latest first. If no
# release is published (404 / no valid tag), fall back to the main
# branch: latest version from raw VERSION, script from raw main -
# only after an explicit confirm, never silently. "Already up to
# date" when current, else download + verify + reinstall.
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
  local json latest="" asset="" checksum_asset="" source="release asset" fallback=0
  json=$(curl -fsSL --proto '=https' --proto-redir '=https' --max-time 20 \
    -H 'Accept: application/vnd.github+json' "$api" 2>/dev/null)
  if [ -n "$json" ]; then
    latest=$(printf '%s' "$json" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"v\{0,1\}\([^"]*\)".*/\1/p' | head -1)
    asset=$(printf '%s' "$json" | grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*wg-manager-with-panel\.sh"' | sed 's/.*"\([^"]*\)"$/\1/' | head -1)
    checksum_asset=$(printf '%s' "$json" | grep -o '"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]*\(wg-manager-with-panel\.sh\.sha256\|SHA256SUMS[^"]*\)"' | sed 's/.*"\([^"]*\)"$/\1/' | head -1)
  fi
  if [ -z "$latest" ] || ! printf '%s' "$latest" | grep -qE '^[0-9]+(\.[0-9]+)*$'; then
    # No release published yet (releases/latest 404) or no valid tag:
    # fall back to the main branch - version from raw VERSION, script
    # from raw main. Confirmed explicitly below, never silent.
    local ver_url="https://raw.githubusercontent.com/$repo/main/VERSION"
    if ! _github_url_ok "$ver_url"; then
      result_err "Update Check Failed. Check the repository and connection."
      pause; return
    fi
    latest=$(curl -fsSL --proto '=https' --proto-redir '=https' --max-time 20 "$ver_url" 2>/dev/null \
      | tr -d ' \t\r\n' | sed 's/^v//')
    if [ -z "$latest" ] || ! printf '%s' "$latest" | grep -qE '^[0-9]+(\.[0-9]+)*$'; then
      result_err "Update Check Failed. Check the repository and connection."
      pause; return
    fi
    fallback=1
    asset="https://raw.githubusercontent.com/$repo/main/wg-manager-with-panel.sh"
    checksum_asset=""
    source="main branch (no release published)"
  fi
  printf '  %sLatest%s      %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$latest" "$NC"
  if ! _ver_newer "$latest" "$OUTBOUND_VERSION"; then
    result_ok "Already up to date."
    pause; return
  fi
  if [ "$fallback" = "1" ]; then
    printf '  %s! No GitHub release published - the update is on the main branch.%s\n' "$YELLOW" "$NC"
    if ! bp_confirm "Download Outbound $latest from the main branch instead?"; then
      result_err "Update Cancelled (no release published)."
      pause; return
    fi
  elif [ -z "$asset" ]; then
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
