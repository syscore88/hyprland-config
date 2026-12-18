#!/usr/bin/env bash
vol=$(pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | grep -oP '\d+%' | head -1 | tr -d '%')
mute=$(pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null | grep -oP '(tak|yes)$')
if [ "$mute" = "tak" ] || [ "$mute" = "yes" ]; then
    echo " muted"
elif [ -z "$vol" ]; then
    echo " N/D"
else
    if [ "$vol" -gt 100 ]; then
        vol=100
    fi
    echo " ${vol}%"
fi
