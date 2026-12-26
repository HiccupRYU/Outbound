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

OUTBOUND_VERSION="2.0.4"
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
1Bn3++I+GCdxeAPCOWmSYcb8Xx4Lq+O8pQUA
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
