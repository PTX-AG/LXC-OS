#!/usr/bin/env bash
# Load the production runtime from the same directory as this file.

_COMMON_DIR="$(cd -- "$(dirname "${BASH_SOURCE[0]:-${0}}")" >/dev/null 2>&1 && pwd -P)"
export COMMUNITY_SCRIPTS_LIB_DIR="${_COMMON_DIR}"

# Re-read the PTY for every dialog. The caller may have swapped stdout and
# stderr to capture the answer, so keep resize messages on the terminal.
lxc_terminal_size() {
  local size
  size=$(stty size 2>/dev/null) || size=$(stty size 2>/dev/null </dev/tty) || size="${LINES:-24} ${COLUMNS:-80}"
  read -r rows cols <<<"$size"
  [[ "$rows" =~ ^[1-9][0-9]*$ ]] || rows=24
  [[ "$cols" =~ ^[1-9][0-9]*$ ]] || cols=80
}

# Only shorten display text. Count a non-ASCII character conservatively as
# two cells and never pass terminal control characters through a list label.
lxc_fit_label() {
  local value="$1" limit="$2" char i cells=0
  value="${value//[[:cntrl:]]/ }"
  fitted="$value"
  if [[ "$value" != *[!\ -~]* ]]; then
    if (( ${#value} > limit )); then fitted="${value:0:limit-3}..."; fi
    return 0
  fi
  fitted=""
  for ((i=0; i<${#value}; i++)); do
    char="${value:i:1}"
    if [[ "$char" == [\ -~] ]]; then cells=$((cells+1)); else cells=$((cells+2)); fi
    if (( cells > limit-3 )); then fitted+="..."; break; fi
    fitted+="$char"
  done
}

# Whiptail consumes /dev/tty directly and has no third button on --yesno.
# Relay just these dialogs through a PTY so B goes back and Ctrl+C cancels.
lxc_choice_dialog() {
  python3 -I -c '
import fcntl, os, pty, select, signal, sys, termios, tty

fd = sys.stdin.fileno()
saved = termios.tcgetattr(fd)
def resize(*unused):
    size = fcntl.ioctl(fd, termios.TIOCGWINSZ, bytes(8))
    fcntl.ioctl(master, termios.TIOCSWINSZ, size)

initial_size = fcntl.ioctl(fd, termios.TIOCGWINSZ, bytes(8))
pid, master = pty.fork()
if not pid:
    fcntl.ioctl(0, termios.TIOCSWINSZ, initial_size)
    os.execvp("whiptail", sys.argv[1:])
status = 255
back = False
def restore_and_exit(*unused):
    raise SystemExit(255)
for sig in (signal.SIGHUP, signal.SIGTERM, signal.SIGINT):
    signal.signal(sig, restore_and_exit)
try:
    resize()
    signal.signal(signal.SIGWINCH, resize)
    tty.setraw(fd)
    while True:
        ready, _, _ = select.select([master, fd], [], [])
        if master in ready:
            try:
                data = os.read(master, 8192)
            except OSError:
                break
            if not data:
                break
            os.write(1, data)
        if fd in ready:
            data = os.read(fd, 256)
            if not data or data in (b"b", b"B", b"\x03"):
                back = True
                status = 255 if data in (b"b", b"B") else 130
                os.kill(pid, signal.SIGTERM)
                os.write(1, b"\x1b[0m\x1b[?25h\x1b[?1049l")
                break
            os.write(master, data)
finally:
    termios.tcsetattr(fd, termios.TCSADRAIN, saved)
    os.close(master)
    _, code = os.waitpid(pid, 0)
    if not back and os.WIFEXITED(code):
        status = os.WEXITSTATUS(code)
sys.exit(status)
' whiptail "$@"
}

whiptail() {
  local -a args=("$@")
  local rows cols fitted i box=-1 stride=0 start end tag=0 label=0 width height
  local title=-1 back=-1 max_width max_height budget visible lines prompt line answer
  local minimum=52 key_label hash detail
  for ((i=0; i<${#args[@]}; i++)); do
    case "${args[i]}" in
      --title) title=$((i+1)); i=$title ;;
      --backtitle) back=$((i+1)); i=$back ;;
      --default-item|--ok-button|--cancel-button|--yes-button|--no-button) i=$((i+1)) ;;
      --menu) box=$i; stride=2; break ;;
      --checklist|--radiolist) box=$i; stride=3; break ;;
      --textbox|--msgbox|--yesno|--inputbox|--passwordbox) box=$i; break ;;
    esac
  done
  if (( box < 0 )); then command whiptail "$@"; return $?; fi
  width=${args[box+3]}
  height=${args[box+2]}
  if (( stride )); then
    start=$((box+5))
    end=${#args[@]}
    for ((i=start; i<end; i+=stride)); do
      case "${args[i]}" in --default-item|--nocancel) end=$i; break ;; esac
      if (( ${#args[i]} > tag )); then tag=${#args[i]}; fi
      if (( ${#args[i+1]} > label )); then label=${#args[i+1]}; fi
    done
    if (( tag+label+16 > width )); then width=$((tag+label+16)); fi
  fi
  # Preserve selection tags verbatim, even when a storage name is long.
  if (( tag+26 > minimum )); then minimum=$((tag+26)); fi
  lxc_terminal_size
  while (( rows < 16 || cols < minimum )); do
    [[ -t 0 ]] || return 255
    printf '\nWindow %sx%s. Resize to %sx16 or larger.\nEnter to retry, Ctrl+C to quit.\n' "$cols" "$rows" "$minimum" >&0 || return 255
    IFS= read -r answer || return 255
    lxc_terminal_size
  done
  max_width=$((cols-4))
  max_height=$((rows-3))
  if (( width < 56 )); then width=56; fi
  if (( width > max_width )); then width=$max_width; fi
  if (( title >= 0 )); then
    lxc_fit_label "${args[title]}" "$((width-8))"
    args[title]="$fitted"
  fi
  if (( back >= 0 )); then
    lxc_fit_label "${wizard_progress:-${args[back]}}" "$((cols-2))"
    args[back]="$fitted"
  fi
  local relay=no
  if [[ "${wizard_buttons:-}" == yes && "${args[box]}" == --yesno && -t 0 ]] && command -v python3 >/dev/null; then
    relay=yes
  fi
  if [[ "${args[box]}" == --textbox && "$title" -ge 0 ]]; then
    # Newt draws the scroll bar over the right edge of a textbox. Use a
    # scrollable list of wrapped lines for the defaults diff instead.
    local -a diff_rows=()
    local n=0
    while IFS= read -r line || [[ -n "$line" ]]; do
      n=$((n+1))
      diff_rows+=("$n" " $line")
    done < <(expand -t 4 <"${args[box+1]}" | fold -w "$((width-22))")
    (( n )) || diff_rows=(1 "No differences")
    whiptail --output-fd 3 --title "${args[title]}" --notags --ok-button Done --nocancel \
      --menu "Use arrows or Page Up/Down to scroll." "$height" "$width" 16 "${diff_rows[@]}" 3>/dev/null
    return $?
  else
    prompt="${args[box+1]//\\n/$'\n'}"
    if [[ "${args[box]}" == --yesno && "${wizard_buttons:-}" == yes ]]; then
      # Center each wrapped line within newt's two-cell side margins.
      local inner=$((width - 4)) centered="" padded hint="← →  Select"
      [[ "$relay" != yes ]] || hint+="     B  Back   Ctrl+C  Cancel"
      while IFS= read -r line; do
        line="${line%"${line##*[! ]}"}"
        printf -v padded '%*s%s' "$(((inner - ${#line}) / 2))" "" "$line"
        centered+="$padded"$'\n'
      done < <(fold -s -w "$inner" <<<"$prompt")
      printf -v padded '%*s%s' "$(((inner - ${#hint}) / 2))" "" "$hint"
      prompt="$centered"$'\n'"$padded"
      args[box+1]="$prompt"
    elif (( max_height < 18 )); then
      prompt="${prompt#$'\n'}"
      prompt="${prompt//$'\n\n'/$'\n'}"
      args[box+1]="$prompt"
    fi
    lines=0
    while IFS= read -r line; do
      if [[ "${wizard_buttons:-}" == yes && "${args[box]}" == --yesno ]]; then
        lines=$((lines+1))
      else
        lines=$((lines+1+${#line}/(width-10)))
      fi
    done <<<"$prompt"
    # Reserve a blank line below the title when the controls still fit.
    if [[ "${args[box]}" != --yesno && "$prompt" != $'\n'* ]] && (( lines + 10 <= max_height )); then
      args[box+1]="\\n${args[box+1]}"
      lines=$((lines+1))
    fi
    if (( stride )); then
      budget=$((width-tag-16))
      for ((i=start+1; i<end; i+=stride)); do
        key_label="${args[i]}"
        # Keep an identifying fingerprint and comment together on narrow screens.
        if [[ "${args[box]}" == --checklist && "$key_label" == SHA256:* && ${#key_label} -gt budget ]]; then
          hash="${key_label%% *}"
          detail="${key_label#* }"
          if (( budget < 59 )); then key_label="${hash:7:10}...${hash: -5} $detail"; fi
        fi
        lxc_fit_label "$key_label" "$budget"
        args[i]="$fitted"
      done
      visible=${args[box+4]}
      if (( visible > (end-start)/stride )); then visible=$(((end-start)/stride)); fi
      if (( visible > max_height-lines-8 )); then visible=$((max_height-lines-8)); fi
      if (( visible < 1 )); then visible=1; fi
      args[box+4]=$visible
      height=$((lines+visible+8))
    elif [[ "${args[box]}" == --yesno ]]; then
      height=$((lines+7))
    elif (( height < lines+8 )); then
      height=$((lines+8))
    fi
  fi
  if (( height > max_height )); then height=$max_height; fi
  args[box+2]=$height
  args[box+3]=$width
  if [[ "$relay" == yes ]]; then
    lxc_choice_dialog "${args[@]}"
  else
    command whiptail "${args[@]}"
  fi
}

# Load build.func and its local core and error handling helpers.
source "${COMMUNITY_SCRIPTS_LIB_DIR}/build.func"
