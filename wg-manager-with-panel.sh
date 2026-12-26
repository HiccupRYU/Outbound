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

OUTBOUND_VERSION="2.0.5"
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
