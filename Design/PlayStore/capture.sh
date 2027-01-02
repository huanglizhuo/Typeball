#!/bin/bash
# Take the raw Play Store captures into raw/<locale>/, then compose the images.
# Usage: capture.sh path/to/typeball.apk  (an emulator must be running, see README.md)
# The tap positions are for a 1280×2856 Pixel 9 Pro screen in portrait, gesture navigation.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
APK="$1"
SERIAL="${SERIAL:-emulator-5584}"
[[ $SERIAL == emulator-* ]] || { echo "emulators only: this clears app data" >&2; exit 1; }
ADB="${ADB:-${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb}"
P=com.clothpath.typeball
IME=$P/.ime.KeyboardService

a() { "$ADB" -s "$SERIAL" "$@"; }
demo() { a shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }
tap() { a shell input tap "$1" "$2"; sleep "${3:-0.25}"; }

# x y of a key; letters, space and the function keys of the letters page.
pos() {
  local row i
  case $1 in
    space) echo 682 2658 ;; enter) echo 1139 2658 ;; comma) echo 267 2658 ;;
    period) echo 976 2658 ;; lang) echo 387 2658 ;; delete) echo 1151 2485 ;;
    *) for row in "qwertyuiop 2126 98" "asdfghjkl 2311 158" "zxcvbnm 2485 278"; do
         set -- "$1" $row
         i="${2%%"$1"*}"
         if [[ $i != "$2" ]]; then echo $(($4 + ${#i} * 1204 / 10)) "$3"; return; fi
       done
       echo "no key: $1" >&2; return 1 ;;
  esac
}
key() { local xy; xy=$(pos "$1"); tap $xy "${2:-0.25}"; }
type_text() { # letters, space, comma and period; capitals come from auto-capitalisation
  local s c
  s=$(tr '[:upper:]' '[:lower:]' <<<"$1")
  for ((n = 0; n < ${#s}; n++)); do
    c=${s:n:1}
    case $c in ' ') key space ;; ,) key comma ;; .) key period ;; *) key "$c" ;; esac
  done
}
shot() { sleep 2; a exec-out screencap -p > "$HERE/raw/$L/$1.png"; echo "raw/$L/$1.png"; }

fresh() { # fresh draft and settings, app in $L
  a shell pm clear $P >/dev/null
  a shell cmd locale set-app-locales $P --locales "$L"
  a shell ime enable $IME >/dev/null
  a shell ime set $IME >/dev/null
  a shell am start -W -n $P/.host.RootActivity >/dev/null
  sleep 2
}
trial() { # $1 = zh to type Chinese; the keyboard starts in English (system language)
  fresh
  tap 604 1443 10 # "Start typing"; the first run unpacks the dictionary
  if [[ ${1:-} == zh ]]; then key lang 2; fi
}

a install -r "$APK" >/dev/null
a shell cmd uimode night no >/dev/null
a shell settings put global sysui_demo_allowed 1
demo enter
demo clock -e hhmm 0941
demo battery -e level 100 -e plugged false
demo network -e wifi show -e level 4 -e fully true
demo network -e mobile hide
demo notifications -e visible false

for L in ${LOCALES:-en-US zh-CN}; do
  mkdir -p "$HERE/raw/$L"

  if [[ $L == zh-CN ]]; then
    trial zh
    type_text "chuangwaixiayule "; key comma; key enter
    type_text "womenyiqihechaba "
    type_text "manman" # a new composition replaces the undo chip in the candidate bar
  else
    trial
    type_text "rain on the window,"; key enter
    type_text "a pot of tea,"; key enter
    type_text "one letter at a ti"
  fi
  shot 01-type

  trial zh
  type_text "zaoshanghao "; key comma; key enter
  type_text "jintiantianqihenhao "; key period; key enter
  type_text "zhognwen"
  shot 02-pinyin

  trial
  type_text "good morning."; key enter
  type_text "please pass teh "
  shot 03-autocorrect
  key delete
  shot check-undo # caption 3: one backspace restores "teh"; look at it, not committed

  fresh
  a shell ime disable $IME >/dev/null # the setup card as a new user sees it
  a shell am force-stop $P
  a shell am start -W -n $P/.host.RootActivity >/dev/null
  shot 04-home

  tap 1207 240 2 # settings
  shot 05-settings
done

demo exit
python3 "$HERE/compose.py"
