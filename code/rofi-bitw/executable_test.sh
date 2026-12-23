#!/usr/bin/env bash
# test.sh — run codes and pinentry-rofi against stub programs. Nothing here
# touches the real vault, clipboard, keyboard or screen.
set -uo pipefail

DIR=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir "$T/bin"
fails=0

stub() { # stub NAME BODY
  printf '#!/usr/bin/env bash\nT=%q\n%s\n' "$T" "$2" >"$T/bin/$1"
  chmod +x "$T/bin/$1"
}

# rofi: logs its arguments and stdin, then answers from a queue of replies.
stub rofi '
n=$(($(cat "$T/rofi.n" 2>/dev/null || echo 0) + 1)); echo "$n" >"$T/rofi.n"
printf "%s\n" "$*" >>"$T/rofi.args"
cat >"$T/rofi.stdin.$n"
[[ -f $T/rofi.movefocus ]] && echo 0xOTHER >"$T/win"
[[ -f $T/rofi.out.$n ]] && cat "$T/rofi.out.$n"
exit "$(cat "$T/rofi.rc.$n" 2>/dev/null || echo 1)"'

stub rbw '
echo "$*" >>"$T/rbw.log"
case $1 in
  unlocked) exit "$(cat "$T/unlocked.rc" 2>/dev/null || echo 0)" ;;
  unlock) [[ -f $T/unlock.err ]] && { cat "$T/unlock.err" >&2; exit 1; }; exit 0 ;;
  register)
    [[ -f $T/register.err ]] && { cat "$T/register.err" >&2; exit 1; }
    [[ -f $T/register.fixes ]] && rm -f "$T/unlock.err" "$T/data/rbw/agent.err"
    exit 0 ;;
  list) cat "$T/list" ;;
  get) [[ $2 == id-nopass ]] && { echo; exit 0; }; echo "pw-$2" ;;
  code) [[ $2 == id-b ]] && { echo "rbw code: entry does not contain a totp secret" >&2; exit 1; }; echo 123456 ;;
esac'

stub wtype '
if [[ ${!#} == - ]]; then printf "text:%s\n" "$(cat)" >>"$T/wtype.log"; else printf "args:%s\n" "$*" >>"$T/wtype.log"; fi'
stub wl-copy 'if [[ ${1:-} == --clear ]]; then : >"$T/clip"; echo cleared >>"$T/clip.log"; else cat >"$T/clip"; fi'
stub wl-paste 'cat "$T/clip" 2>/dev/null'
stub notify-send 'printf "%s\n" "$*" >>"$T/notify.log"'
stub hyprctl 'printf "{\"address\":\"%s\"}\n" "$(cat "$T/win")"'

# Row with an empty username and folder, a non-login, and names out of order.
printf '%s\t%s\t%s\t%s\t%s\n' \
  id-z 'zulu' 'zed@example.com' 'Work' 'Login' \
  id-note 'a secret note' '' '' 'Note' \
  id-b 'Bravo' '' '' 'Login' \
  id-a 'alpha' 'al' '' 'Login' \
  id-nopass 'charlie' 'chuck' '' 'Login' >"$T/list.fixture"

reset() {
  rm -f "$T"/rofi.* "$T"/*.log "$T/clip" "$T/unlocked.rc" "$T/unlock.err" "$T"/register.* "$T/keys"
  rm -rf "$T/data"
  cp "$T/list.fixture" "$T/list"
  echo 0xSTART >"$T/win"
}

reply() { # reply N EXIT_CODE [OUTPUT]
  echo "$2" >"$T/rofi.rc.$1"
  [[ $# -ge 3 ]] && echo "$3" >"$T/rofi.out.$1"
  return 0
}

run() {
  PATH="$T/bin:$PATH" HYPRLAND_INSTANCE_SIGNATURE=test XDG_RUNTIME_DIR="$T" XDG_DATA_HOME="$T/data" CODES_KEY_FILE="$T/keys" \
    CODES_TYPE_DELAY=0 "$DIR/codes" "$@" </dev/null
}

check() { # check DESCRIPTION ACTUAL EXPECTED
  if [[ $2 == "$3" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1"
    printf '       expected: %q\n       actual:   %q\n' "$3" "$2"
    fails=$((fails + 1))
  fi
}
file() { cat "$T/$1" 2>/dev/null; }

# Sorted logins are: 0 alpha, 1 Bravo, 2 charlie, 3 zulu. The note is hidden.

reset; reply 1 0 3; run --clear 1
check "menu lists logins only, sorted, aligned" "$(file rofi.stdin.1)" \
  $'alpha    al\nBravo    \ncharlie  chuck\nzulu     zed@example.com  [Work]'
check "Enter copies the password of the chosen row" "$(file clip)" "pw-id-z"
check "copy notification" "$(file notify.log)" "-a codes -t 1000 zulu Password copied. Clears in 1s."
sleep 1.6
check "clipboard cleared after the timeout" "$(file clip.log)" "cleared"

reset; reply 1 0 0; run --clear 1; echo "something else" >"$T/clip"; sleep 1.6
check "clipboard left alone if it changed" "$(file clip)" "something else"

reset; reply 1 0 1; run --no-clear
check "row with empty username maps to the right id" "$(file clip)" "pw-id-b"

reset; reply 1 0 2; run
check "entry without a password copies nothing" "$(file clip)" ""
check "entry without a password notifies" "$(file notify.log)" "-a codes charlie This entry has no password."

reset; reply 1 10 3; run
check "Alt+1 types user, Tab, password" "$(file wtype.log)" $'text:zed@example.com\nargs:-k Tab\ntext:pw-id-z'

reset; reply 1 10 1; run
check "Alt+1 without a username types only the password" "$(file wtype.log)" "text:pw-id-b"

reset; reply 1 11 0; run
check "Alt+2 types the username" "$(file wtype.log)" "text:al"

reset; reply 1 12 0; run
check "Alt+3 types the password" "$(file wtype.log)" "text:pw-id-a"

reset; reply 1 13 0; run
check "Alt+4 types the TOTP" "$(file wtype.log)" "text:123456"

reset; reply 1 14 0; run --no-clear
check "Alt+t copies the TOTP" "$(file clip)" "123456"

reset; reply 1 14 1; run
check "TOTP error is shown, nothing copied" "$(file clip)$(file notify.log)" \
  "-a codes -u critical Bravo rbw code: entry does not contain a totp secret"

reset; touch "$T/rofi.movefocus"; reply 1 12 0; run
check "focus moved: nothing is typed" "$(file wtype.log)" ""
check "focus moved: user is told" "$(file notify.log)" \
  "-a codes -u critical alpha Not typing: the window you started from is no longer focused."

reset; reply 1 15; reply 2 1; run
check "Alt+r syncs and reopens the menu" "$(file rofi.n) $(grep -c '^sync$' "$T/rbw.log")" "2 1"

reset; reply 1 16; run
check "Alt+L locks" "$(grep -c '^lock$' "$T/rbw.log") $(file notify.log)" "1 -a codes Bitwarden Vault locked."

reset; reply 1 1; run; rc=$?
check "Escape does nothing" "$rc $(file clip)$(file wtype.log)$(file notify.log)" "0 "

reset; echo 1 >"$T/unlocked.rc"; echo "rbw unlock: failed to read password from pinentry: pinentry cancelled" >"$T/unlock.err"
run; rc=$?
check "cancelled unlock exits quietly, no menu" "$rc $(file rofi.args)" "0 "

reset; echo 1 >"$T/unlocked.rc"; echo "rbw unlock: failed to find email address in config" >"$T/unlock.err"
reply 1 0; run; rc=$?
check "failed unlock shows the error" "$rc $(file rofi.args | sed 's/ -theme-str.*//')" \
  $'1 -e Could not unlock Bitwarden:\nrbw unlock: failed to find email address in config'
check "failed unlock opens no menu" "$(file rofi.n)" "1"

new_device() { # the state rbw is in when Bitwarden demands the emailed code
  echo 1 >"$T/unlocked.rc"
  echo "rbw unlock: failed to log in to bitwarden instance: api request returned error: 400" >"$T/unlock.err"
  mkdir -p "$T/data/rbw"
  echo 'error_description: Some("New device verification required")' >"$T/data/rbw/agent.err"
}

reset; new_device; reply 1 0; run
check "new device, no key file: explains what to do" "$(file rofi.args | sed -n 1p)" \
  "-e Bitwarden wants to verify this new device by email, and rbw cannot enter that code."
check "new device, no key file: does not try to register" "$(grep -c '^register$' "$T/rbw.log")" "0"

reset; new_device; touch "$T/keys" "$T/register.fixes"; reply 1 0 0; run --no-clear
check "new device with key file: registers, unlocks again, carries on" \
  "$(sed -n '1,5p' "$T/rbw.log" | tr '\n' ' ')$(file clip)" \
  "unlocked unlock register unlock list --fields id,name,user,folder,type pw-id-a"

reset; new_device; touch "$T/keys"; echo "rbw register: incorrect api key" >"$T/register.err"; reply 1 0; run
check "bad API key is reported" "$(file rofi.args | sed -n 2p | sed 's/ -theme-str.*//')" "rbw register: incorrect api key"

reset; new_device; touch "$T/keys"; reply 1 0; run
check "registered but still refused: says so, no loop" \
  "$(grep -c '^register$' "$T/rbw.log") $(file rofi.args | sed -n 2p | sed 's/ -theme-str.*//')" \
  "1 This device is registered, but Bitwarden still asks for the emailed code, which rbw cannot enter."

reset; echo 1 >"$T/unlocked.rc"; reply 1 0 0; run --no-clear
check "locked vault is unlocked first" "$(sed -n '1,3p' "$T/rbw.log" | tr '\n' ' ')" \
  "unlocked unlock list --fields id,name,user,folder,type "

# --- pinentry-rofi ---
pinentry() { PATH="$T/bin:$PATH" CODES_KEY_FILE="$T/keys" "$DIR/pinentry-rofi" -o 0; }

reset; reply 1 0 '100% sure'
out=$(printf 'SETTITLE rbw\nSETPROMPT Master Password\nSETDESC Unlock the local database for %%27default%%27\nGETPIN\n' | pinentry)
check "pinentry answers one line per command and encodes the pin" "$out" \
  $'OK Pleased to meet you\nOK\nOK\nOK\nD 100%25 sure\nOK'
check "pinentry passes prompt and decoded description to rofi" "$(file rofi.args | sed 's/ -theme-str.*//')" \
  "-dmenu -l 0 -p Master Password -password -mesg Unlock the local database for 'default'"
check "pinentry keeps rofi off the protocol pipe" "$(file rofi.stdin.1)" ""

reset; reply 1 0 abc
printf 'SETPROMPT API key client__id\nGETPIN\n' | pinentry >/dev/null
check "pinentry shows the API key id unmasked" "$(file rofi.args | sed 's/ -theme-str.*//')" "-dmenu -l 0 -p API key client_id"

reset; printf '%s\n' '# api key' 'export BW_CLIENT_ID=user.abc-123' "  export BW_CLIENT_SECRET='s3cr%t value'  " >"$T/keys"
out=$(printf 'SETPROMPT API key client__id\nGETPIN\n' | pinentry)
check "pinentry answers the API key id from the key file" "$out" $'OK Pleased to meet you\nOK\nD user.abc-123\nOK'
out=$(printf 'SETPROMPT API key client__secret\nGETPIN\n' | pinentry)
check "pinentry answers the API key secret (quotes stripped, encoded)" "$out" $'OK Pleased to meet you\nOK\nD s3cr%25t value\nOK'
check "pinentry opens no prompt for the API key" "$(file rofi.n)" ""
reply 1 0 hunter2
out=$(printf 'SETPROMPT Master Password\nGETPIN\n' | pinentry)
check "pinentry still asks for the master password" "$out $(file rofi.n)" $'OK Pleased to meet you\nOK\nD hunter2\nOK 1'

reset; reply 1 1
out=$(printf 'GETPIN\n' | pinentry)
check "pinentry reports cancel" "$out" $'OK Pleased to meet you\nERR 83886179 Operation cancelled <Pinentry>'

echo
if ((fails)); then echo "$fails test(s) failed"; exit 1; fi
echo "all tests passed"
