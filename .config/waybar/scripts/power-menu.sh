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
    L_POWEROFF="Wyłączyć system"
    L_REBOOT="Uruchomić ponownie"
    L_LOGOUT="Wyloguj"
    L_PROMPT="Zasilanie"
else
    L_POWEROFF="Shut down"
    L_REBOOT="Reboot"
    L_LOGOUT="Log out"
    L_PROMPT="Power"
fi

WOFI_ARGS=(--dmenu --prompt "$L_PROMPT" --width 320 --hide-scroll --cache-file /dev/null)
STYLE_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/wofi/power-menu.css"
[[ -f "$STYLE_FILE" ]] && WOFI_ARGS+=(--style "$STYLE_FILE")

choice=$(printf '%s\n%s\n%s' "$L_POWEROFF" "$L_REBOOT" "$L_LOGOUT" | wofi "${WOFI_ARGS[@]}")

case "$choice" in
  "$L_POWEROFF") systemctl poweroff ;;
  "$L_REBOOT") systemctl reboot ;;
  "$L_LOGOUT") hyprctl dispatch exit ;;
esac
