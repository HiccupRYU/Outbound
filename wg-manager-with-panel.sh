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
F/fBOInDGxDOSZMMM+b/Atv7pzG8pQUA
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
