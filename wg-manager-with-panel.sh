#!/bin/bash
# Outbound installer: writes the CLI below, then installs it.
if ! sudo tee /usr/local/bin/wg-manager.new > /dev/null << 'MAIN_EOF'
#!/bin/bash
# ==================================================
# Outbound - original "signal" CLI (fixed theme)
# + Web Panel (menu 5 / webpanel): Liquid Glass panel on port 7788
# The CLI look is Outbound's own: /\ mark, 01 - rows, plain aligned status rows,
# bold white / blue / gray, red for danger only. No Theme menu.
# Web panel: Liquid Glass UI, AGPL-3.0.
# ==================================================

OUTBOUND_VERSION="2.0.6"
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
  printf '  %s▸%s %sOUTBOUND%s %s· v%s%s\n' "$BLUE" "$NC" "$WHITE" "$NC" "$GRAY" "$OUTBOUND_VERSION" "$NC"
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
  printf '  %sOutbound%s  %sv%s%s\n' "$WHITE" "$NC" "$BLUE" "$OUTBOUND_VERSION" "$NC"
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
# gzip+base64 so this script stays fully self-contained: menu 5 installs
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
jPm/GAi5z7qmBQA=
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
    ui_sep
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

# _update_restart_cli LATEST: after a successful install the running
# process is still the OLD code, so replace it with the new CLI
# (exec) instead of returning to the old menu. The operation lock is
# released and the terminal restored first. Non-TTY (pipe/script)
# never execs: it just tells the user to reopen. Returns non-zero
# when it did not exec, so the caller can pause as before.
_update_restart_cli() {
  local latest="$1" target="${OUTBOUND_CLI_BIN:-/usr/local/bin/outbound}"
  [ -x "$target" ] || target="/usr/local/bin/wg-manager"
  if [ -t 0 ] && [ -t 1 ] && [ -x "$target" ]; then
    printf '  %sUpdated to %s - restarting...%s\n' "$WHITE" "$latest" "$NC"
    printf '\033[?25h'
    stty sane 2>/dev/null || true
    while [ "${_WGM_LOCK_DEPTH:-0}" -gt 0 ]; do wgm_unlock; done
    exec "$target"
    # exec only returns on failure
    result_err "Could Not Restart The CLI. Run: sudo outbound"
    return 1
  fi
  printf '  %sUpdated to %s. Reopen the CLI to use it: sudo outbound%s\n' \
    "$LIGHT" "$latest" "$NC"
  return 1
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
    pause
  elif [ $rc -ne 0 ]; then
    # new CLI is installed but restore/restart had errors: let the
    # user read them, then still restart into the new CLI
    result_err "Updated To $latest, But Restore/Restart Had Errors."
    printf '  %sBackup:%s %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$backup" "$NC"
    pause
    _update_restart_cli "$latest" || pause
  else
    result_ok "Updated To $latest."
    printf '  %sBackup:%s %s%s%s\n' "$GRAY" "$NC" "$LIGHT" "$backup" "$NC"
    _update_restart_cli "$latest" || pause
  fi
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
    ui_item 5 "Web Panel"  "link, login code, port"
    ui_item 6 "Optimize"   "BBR, buffers, limits"
    ui_item 7 "Watchdog"   "auto-reconnect stale tunnels"
    ui_item 8 "System"     "install, migrate, check"
    ui_item 9 "Update"     "latest version from GitHub"
    ui_item 10 "Uninstall" "remove everything" "$RED" "$RED"
    ui_item 0 "Exit"       ""
    echo ""
    _choice_loop choice 10 0 "$(menu_prompt main)" setup manage outbounds backup webpanel optimize watchdog system update check migrate exit q

    case $choice in
      1|setup) add_tunnel ;;
      2|manage) manage_menu ;;
      3|outbounds) show_outbounds ;;
      4|backup) backup_menu ;;
      5|webpanel) panel_menu ;;
      6|optimize) optimize_menu ;;
      7|watchdog) watchdog_menu ;;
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
