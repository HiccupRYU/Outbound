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
  printf '  %sTeleGram : none  |  GitHub : none%s\n' "$GRAY" "$NC"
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
9lZnW5rrPUnVr8fdbD3LuFyK/2QS2K6ZYU7xH8Oysba9xs20+tvpOv96km49bjbl3Wa/ww1uZ+v9
zjZ+NfuPu9tdBqaD/1zrDhol/w9fs+b6k3Uut/Y4bW1w3c7W4560vNZ9vCEjT7doFra4t80nW6n0
keK/8Hix46RDh4syzKBVZjAcLTrZvIoow+I9lcz+eppN+kEXBFVSwYWmWNdJhZKOEndlj/yoyUYn
LIcWrML31N+2mJYf64wwT1tbpgNq9ahrvuwma+trRrx0kWyv1Lp1vPqh1dwxmTlmJ53ao5uLRWz+
iT67EY/psK63tmi/iQyuP5rQTIxX17eIjTrx3v1xfWsVbzvJ+I9bdqj95CLZvdi7+GGjubK52W66
aUGkc7rpROi6XztRfzsRoPCS0tMqHEAi+CLPWSSicrT1TxK7QPm80T8BBIWXnROtE82RpOjCSlhf
nyT3mHmNF22D1p5G6Pn9GiGMpv/QiGrO058m/ZMvXwieHQypg9/P6TdGIquBwXbBqOtcQDRSvFiB
UweNsx2u9E9Wwh39uWM+w8nwhGWnVKbjlsHU6FIctOCSFSxt2oVumZ4uM5mm3eH8ut3Y3HS/D702
WG7b5gADXbfUuS4F+XK9B+d41uG1z3HM4Nq44yYs6sIxuoAAH2G2csDmO6Jl5+gKKmfJEdFMeTGb
XCZN9ZvmxvwW0y3ERufHKZ1vtD/VjPKry1k63VevlZVIAYS31BmhKzpn856aBUEp254ms8gBTNKD
HB27qUHs16PZcamL/XO6yww0rSnCRbi7BNTygGkiVlbczYw+EzMMXYZBk9FwWkQ1Dt1cJMkSeRw3
3UE7DMI4n7dvFsJI4uORLnuc3LBt1rz9ofOvxBY1iPMbnoxrN4vYLkG0MBNOVQhCZ6T0Ijch5+lh
NzGvo/LAte2Tru2uw+4mWGiXmYWcPimVq6Pcjo1pL9+gv+5mtWaMSpGDWEbF0Iz1u7qUYe6wSLJO
ZjW6W6RnbpKdKXTBeKcg2JOn9lGTaTexi/C0C4a0jsOnU11qZ7iy4g1nnEyhtcRsJ3ZyDcOLC08z
KmC+l/ANJVq4UTU6SWvHe73Gr3v0ulRjnT8NizU2+PV5VY3HUmN8UfVxDUdUj1PDMiQ7zkNPM/de
BQLAFhlWtLjhFjivKPDYa2F8USiym6w3v/tu/DRZF8iJII/r681SqSdS6olT6klzZbtiyp64HfZP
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
