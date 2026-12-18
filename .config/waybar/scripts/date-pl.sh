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
    days=(niedziela poniedziałek wtorek środa czwartek piątek sobota)
    months=(styczeń luty marzec kwiecień maj czerwiec lipiec sierpień wrzesień październik listopad grudzień)
else
    days=(Sunday Monday Tuesday Wednesday Thursday Friday Saturday)
    months=(January February March April May June July August September October November December)
fi
dow=$(date +%w)
day=$(date +%-d)
month=$(date +%-m)
year=$(date +%Y)
time=$(date +%H:%M)
echo "${days[$dow]}, $day ${months[$((month-1))]} $year $time"
