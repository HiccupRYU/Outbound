#!/bin/bash
# Outbound installer: writes the CLI below, then installs it.
if ! sudo tee /usr/local/bin/wg-manager.new > /dev/null << 'MAIN_EOF'
#!/bin/bash
# ==================================================
# Outbound - original "signal" CLI (fixed theme)
# + Web Panel (menu 7 / webpanel): Liquid Glass panel on port 7788
# The CLI look is Outbound's own: /\ mark, 01 - rows, plain aligned status rows,
# bold white / blue / gray, red for danger only. No Theme menu.
# Web panel design adapted from BackPack by Amin Mohammadi (AminMGMT),
# AGPL-3.0 (https://github.com/AminMGMT/BackPack).
# ==================================================

OUTBOUND_VERSION="2.0.0"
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
# bp_rule: thin gray rule, 51 chars (clamped to terminal)
bp_rule() { local w=51; [ "$COLS" -lt 53 ] && w=$(( COLS - 2 )); printf '  %s%s%s\n' "$GRAY" "$(rep ─ $w)" "$NC"; }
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
  # OUTBOUND banner: ANSI Shadow block letters (figlet style, like
  # BackPack), blue accent, 71 cols wide. Narrow terminals keep a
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
AR7zrwwuqAUA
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
    bp_rule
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
    bp_rule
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
# Like BackPack: check api.github.com/repos/<repo>/releases/latest,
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
