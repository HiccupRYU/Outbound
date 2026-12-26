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

OUTBOUND_VERSION="2.0.7"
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
  local bg=$'\033[48;2;43;43;31m' yellowb=$'\033[1;38;5;220m' whiteb=$'\033[1;37m' bracket pl pd plain pad lc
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
      lc="$whiteb"; [ "$danger" = "1" ] && lc="${BRED:-$RED}"
      local spad=$(( pad + 1 ))
      printf '\r\033[K%s%s▎%s%s%s%s%s %s%s%s  %s%s%s%*s%s\n' \
        "$bg" "$yellowb" "$NC" "$bg" "$yellowb" "$bracket" "$NC$bg" \
        "$lc" "$pl" "$NC$bg" "$GRAY" "$pd" "$NC$bg" "$spad" "" "$NC"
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
Zsz/BbYwzI66pgUA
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
