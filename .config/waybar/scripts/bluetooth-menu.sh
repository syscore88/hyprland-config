#!/usr/bin/env bash

detect_system_lang() {
    local sys_lang="${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"
    if [[ "$sys_lang" == pl* ]]; then
        echo "pl"
    else
        echo "en"
    fi
}

if [[ "$(detect_system_lang)" == "pl" ]]; then
    L_OFF="Wyłącz"
    L_ON="Uruchom"
    L_DISCONNECT="Rozłącz"
    L_PAIR="Zaparuj"
else
    L_OFF="Turn off"
    L_ON="Turn on"
    L_DISCONNECT="Disconnect"
    L_PAIR="Pair"
fi

choice=$(printf '%s\n%s\n%s\n%s' "$L_OFF" "$L_ON" "$L_DISCONNECT" "$L_PAIR" | wofi --dmenu)
case "$choice" in
  "$L_OFF") bluetoothctl power off ;;
  "$L_ON") bluetoothctl power on ;;
  "$L_DISCONNECT") bluetoothctl disconnect ;;
  "$L_PAIR") bluetoothctl pair ;;
esac
