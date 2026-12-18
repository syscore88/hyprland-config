#!/usr/bin/env bash

detect_system_lang() {
    local sys_lang="${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"
    if [[ "$sys_lang" == pl* ]]; then
        echo "pl"
    else
        echo "en"
    fi
}

lang="$(detect_system_lang)"
if [[ "$lang" == "pl" ]]; then
    L_PLACE="Miejscowość"
    L_UNKNOWN="Nieznana lokalizacja"
else
    L_PLACE="Location"
    L_UNKNOWN="Unknown location"
fi

# Try GPS/geoclue location first, fall back to IP auto-detect
loc_query=""
if command -v /usr/lib/geoclue-2.0/demos/where-am-i >/dev/null 2>&1; then
  geo=$(timeout 8 /usr/lib/geoclue-2.0/demos/where-am-i -t 5 -a 8 2>/dev/null)
  lat=$(printf '%s\n' "$geo" | awk -F: '/Latitude/ {gsub(/^[ \t]+|[ \t]+$/,"",$2); print $2; exit}')
  lon=$(printf '%s\n' "$geo" | awk -F: '/Longitude/ {gsub(/^[ \t]+|[ \t]+$/,"",$2); print $2; exit}')
  if [ -n "$lat" ] && [ -n "$lon" ]; then
    loc_query="${lat},${lon}"
  fi
fi

if [ -n "$loc_query" ]; then
  d=$(curl -sf "https://wttr.in/${loc_query}?format=%c+%t|%l&lang=${lang}" 2>/dev/null)
else
  d=$(curl -sf "https://wttr.in/?format=%c+%t|%l&lang=${lang}" 2>/dev/null)
fi

t="${d%%|*}"
l="${d#*|}"
[ -z "$t" ] && t="?"
[ -z "$l" ] && l="$L_UNKNOWN"
python3 -c 'import json,sys; t,l,p=sys.argv[1],sys.argv[2],sys.argv[3]; print(json.dumps({"text":t,"tooltip":p+": "+l+"\n"+t}, ensure_ascii=False))' "$t" "$l" "$L_PLACE"
