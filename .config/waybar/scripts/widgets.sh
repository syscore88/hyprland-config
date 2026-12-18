#!/usr/bin/env bash
# Pogoda
weather=$(curl -s --max-time 5 "https://wttr.in/?format=%c+%t" 2>/dev/null)
if [ -z "$weather" ]; then
    weather="摒 N/D"
else
    weather="摒 $weather"
fi

# Prędkość internetu
interface="wlan0"
mkdir -p /tmp
if [ ! -f "/tmp/waybar_net_last_rx_${interface}" ]; then
    echo "0" > "/tmp/waybar_net_last_rx_${interface}"
    echo "0" > "/tmp/waybar_net_last_tx_${interface}"
    echo "0" > "/tmp/waybar_net_last_time_${interface}"
fi

last_rx=$(cat "/tmp/waybar_net_last_rx_${interface}" 2>/dev/null || echo 0)
last_tx=$(cat "/tmp/waybar_net_last_tx_${interface}" 2>/dev/null || echo 0)
last_time=$(cat "/tmp/waybar_net_last_time_${interface}" 2>/dev/null || echo 0)

curr_rx=$(cat "/sys/class/net/${interface}/statistics/rx_bytes" 2>/dev/null || echo 0)
curr_tx=$(cat "/sys/class/net/${interface}/statistics/tx_bytes" 2>/dev/null || echo 0)
curr_time=$(date +%s%N)

if [ "$last_time" = "0" ]; then
    net="↓0B/s ↑0B/s"
    echo "$curr_rx" > "/tmp/waybar_net_last_rx_${interface}"
    echo "$curr_tx" > "/tmp/waybar_net_last_tx_${interface}"
    echo "$curr_time" > "/tmp/waybar_net_last_time_${interface}"
else
    time_diff=$(( (curr_time - last_time) / 1000000 ))
    [ "$time_diff" -lt 100 ] && time_diff=100
    rx_diff=$(( curr_rx - last_rx ))
    tx_diff=$(( curr_tx - last_tx ))
    rx_speed=$(( rx_diff * 1000 / time_diff ))
    tx_speed=$(( tx_diff * 1000 / time_diff ))

    format_speed() {
        local s=$1
        if [ $s -gt 1048576 ]; then echo "$(( s / 1048576 ))MB/s";
        elif [ $s -gt 1024 ]; then echo "$(( s / 1024 ))KB/s";
        else echo "${s}B/s"; fi
    }

    net="↓$(format_speed $rx_speed) ↑$(format_speed $tx_speed)"
    echo "$curr_rx" > "/tmp/waybar_net_last_rx_${interface}"
    echo "$curr_tx" > "/tmp/waybar_net_last_tx_${interface}"
    echo "$curr_time" > "/tmp/waybar_net_last_time_${interface}"
fi

echo "${weather}  |  ${net}"
