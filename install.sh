#!/usr/bin/env bash
# ===================================
# SKRYPT KONFIGURACJI HYPRLAND
# ===================================

set -Eeuo pipefail

FAILED_PACKAGES=()
export DEBIAN_FRONTEND=noninteractive
export PATH="/usr/sbin:/sbin:$PATH"

detect_system_lang() {
    local sys_lang="${LANG:-}"
    [[ -z "$sys_lang" ]] && sys_lang="${LC_ALL:-${LC_MESSAGES:-}}"
    if [[ "$sys_lang" == pl_PL* || "$sys_lang" == pl* ]]; then
        echo "pl"
    else
        echo "en"
    fi
}
SCRIPT_LANG="$(detect_system_lang)"

INFO='\033[0;34m'
SUCCESS='\033[0;32m'
WARN='\033[0;33m'
ERR='\033[0;31m'
NC='\033[0m'

TMP_LOG="$(mktemp /tmp/install-log.XXXXXX)"
LOG_FILE="$HOME/install_error_$(date +%Y%m%d_%H%M%S).log"

exec 3>&1
exec >>"$TMP_LOG" 2>&1

cleanup_on_exit() {
    local exit_code=$?
    set +e
    trap - ERR
    declare -F restore_packagekit >/dev/null && restore_packagekit || true
    [ -n "${SUDO_KEEPALIVE_PID:-}" ] && kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
    printf '\033[?7h' >&3
    if [ "$exit_code" -ne 0 ] || [ "${#FAILED_PACKAGES[@]}" -gt 0 ]; then
        echo -e "\n" >&3
        cp -f "$TMP_LOG" "$LOG_FILE" 2>/dev/null || true
        if [ "$exit_code" -ne 0 ]; then
            if [[ "$SCRIPT_LANG" == "pl" ]]; then
                echo -e "${ERR}[X] Wystąpił błąd (kod: $exit_code). Szczegółowy log zapisano w: $LOG_FILE${NC}" >&3
            else
                echo -e "${ERR}[X] An error occurred (code: $exit_code). Detailed log saved to: $LOG_FILE${NC}" >&3
            fi
        else
            if [[ "$SCRIPT_LANG" == "pl" ]]; then
                echo -e "${WARN}[!] Niektóre pakiety nie zostały zainstalowane. Log zapisano w: $LOG_FILE${NC}" >&3
            else
                echo -e "${WARN}[!] Some packages failed to install. Log saved to: $LOG_FILE${NC}" >&3
            fi
        fi
    fi
    rm -f "$TMP_LOG"
    local do_reboot=0
    [ "$exit_code" -eq 0 ] && [ "${DO_REBOOT:-0}" = "1" ] && do_reboot=1
    if [ "${SUDO_READY:-0}" = "1" ]; then
        sudo sh -c 'rm -f "$1" "$2"; systemctl try-restart polkit 2>/dev/null || true; if [ "$3" = 1 ]; then systemctl reboot 2>/dev/null || reboot; fi' _ \
            "${RUN0_NOPASSWD_FILE:-/etc/polkit-1/rules.d/51-run0-nopasswd.rules}" \
            "/etc/sudoers.d/99-temp-installer" \
            "$do_reboot" || true
    fi
}
trap cleanup_on_exit EXIT

_pick_msg() { [[ "$SCRIPT_LANG" == "pl" ]] && echo "$1" || echo "$2"; }
_log_write() {
    echo -e "$1"
    printf '\r\033[K%b\n' "$1" >&3
    cp -f "$TMP_LOG" "$LOG_FILE" 2>/dev/null || true
}
log_info()  { local m; m="$(_pick_msg "$1" "$2")"; _log_write "${INFO}==> $m${NC}"; }
log_ok()    { local m; m="$(_pick_msg "$1" "$2")"; _log_write "${SUCCESS}[OK] $m${NC}"; }
log_err()   { local m; m="$(_pick_msg "$1" "$2")"; _log_write "${ERR}[X] ERROR: $m${NC}"; }
log_warn()  { local m; m="$(_pick_msg "$1" "$2")"; _log_write "${WARN}[!] WARN: $m${NC}"; }

trap 'log_err "Błąd w linii $LINENO. Polecenie: $BASH_COMMAND" "Error at line $LINENO. Command: $BASH_COMMAND"' ERR

PACKAGEKIT_MASKED=0
PACKAGEKIT_UNITS=(packagekit.service packagekit-offline-update.service)

disable_packagekit() {
    [[ "${PACKAGEKIT_MASKED:-0}" -eq 1 ]] && return 0
    local kill_cmd="pkill -x packagekitd"
    command -v killall >/dev/null 2>&1 && kill_cmd="killall -q packagekitd"
    sudo bash -c "systemctl stop ${PACKAGEKIT_UNITS[*]} 2>/dev/null; $kill_cmd 2>/dev/null; systemctl mask ${PACKAGEKIT_UNITS[*]} 2>/dev/null; true"
    PACKAGEKIT_MASKED=1
}

restore_packagekit() {
    [[ "${PACKAGEKIT_MASKED:-0}" -eq 1 ]] || return 0
    sudo systemctl unmask "${PACKAGEKIT_UNITS[@]}" 2>/dev/null || true
    PACKAGEKIT_MASKED=0
}

_pkg_lock_busy() {
    local f
    for f in /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock \
             /run/zypp.pid /var/run/zypp.pid /var/lib/pacman/db.lck \
             /var/cache/dnf/metadata_lock.pid /var/lib/rpm/.rpm.lock; do
        [[ -e "$f" ]] || continue
        sudo fuser "$f" >/dev/null 2>&1 && return 0
    done
    pgrep -x 'apt|apt-get|dpkg|zypper|pacman|dnf|dnf5|xbps-install|packagekitd' >/dev/null 2>&1 && return 0
    return 1
}

wait_for_pkg_lock() {
    local timeout="${1:-300}" waited=0
    disable_packagekit
    while _pkg_lock_busy; do
        if (( waited >= timeout )); then
            log_warn "Blokada menedżera pakietów trwa ponad ${timeout}s - kontynuuję mimo to." \
                     "Package manager lock held for over ${timeout}s - continuing anyway."
            break
        fi
        sleep 3
        waited=$(( waited + 3 ))
    done
}

show_progress() {
    local step=$1
    local total=$2
    local msg=$3
    local percent=$(( step * 100 / total ))
    local cols
    cols=$(stty size </dev/tty 2>/dev/null || true)
    cols="${cols##* }"
    [[ "$cols" =~ ^[0-9]+$ ]] && (( cols > 0 )) || cols=80

    local bar_width=50
    local reserved=14
    if (( cols - reserved < bar_width )); then
        bar_width=$(( cols - reserved ))
        (( bar_width < 10 )) && bar_width=10
    fi

    local overhead=$(( bar_width + reserved ))
    local avail=$(( cols - overhead ))
    if (( avail < 5 )); then avail=5; fi
    if (( ${#msg} > avail )); then
        msg="${msg:0:$((avail - 3))}..."
    fi

    local filled=$(( percent * bar_width / 100 ))
    local empty=$(( bar_width - filled ))

    local bar_filled=""
    local bar_empty=""
    if [ $filled -gt 0 ]; then printf -v bar_filled '%*s' "$filled" ''; bar_filled="${bar_filled// /#}"; fi
    if [ $empty -gt 0 ]; then printf -v bar_empty '%*s' "$empty" ''; bar_empty="${bar_empty// /-}"; fi

    printf "\r\033[K[\033[1;32m%s\033[0;90m%s\033[0m] %3d%% | \033[1;36m%s\033[0m" "$bar_filled" "$bar_empty" "$percent" "$msg" >&3
}

if [[ "$SCRIPT_LANG" == "pl" ]]; then
    MSG_PREP="[1/4] Przygotowywanie..."
    MSG_INSTALL="[2/4] Instalacja..."
    MSG_OPTIMIZE="[3/4] Optymalizacja..."
    MSG_FINALIZE="[4/4] Finalizowanie..."
else
    MSG_PREP="[1/4] Preparing..."
    MSG_INSTALL="[2/4] Installation..."
    MSG_OPTIMIZE="[3/4] Optimization..."
    MSG_FINALIZE="[4/4] Finalizing..."
fi

TOTAL_STEPS=6

CURRENT_USER=$(whoami)
USER_PICTURES_DIR="$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Pictures")"
if [[ -z "$USER_PICTURES_DIR" || "${USER_PICTURES_DIR%/}" == "${HOME%/}" ]]; then
    USER_PICTURES_DIR="$HOME/Pictures"
fi
wallpaper_PATH="$USER_PICTURES_DIR/wallpaper.jpg"
LOGIN_WALLPAPER_PATH="/usr/share/backgrounds/login-wallpaper.png"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# WALIDACJA UŻYTKOWNIKA
if [[ "$EUID" -eq 0 ]]; then
    if [[ "$SCRIPT_LANG" == "pl" ]]; then
        echo -e "${ERR}[X] Nie uruchamiaj skryptu jako root. Uruchom jako zwykły użytkownik z sudo.${NC}" >&3
    else
        echo -e "${ERR}[X] Do not run this script as root. Run as a normal user with sudo.${NC}" >&3
    fi
    exit 1
fi

# ==========================================
# 1. UPRAWNIENIA TYMCZASOWE (SUDO / POLKIT)
# ==========================================
RUN0_NOPASSWD_FILE="/etc/polkit-1/rules.d/51-run0-nopasswd.rules"
USE_RUN0=0
if command -v run0 >/dev/null 2>&1; then
    if ! command -v visudo >/dev/null 2>&1 || grep -qi "run0" <<<"$(sudo --version 2>/dev/null || true)"; then
        USE_RUN0=1
    fi
fi

printf '\033[?7h' >&3
SUDO_READY=0
if [[ "$USE_RUN0" -eq 1 ]]; then
    RUN0_RULE_TMP="$(mktemp)"
    cat > "$RUN0_RULE_TMP" <<POLKIT_RULE_EOF
polkit.addRule(function(action, subject) {
    if (subject.user == "$CURRENT_USER") {
        return polkit.Result.YES;
    }
});
POLKIT_RULE_EOF
    sudo mkdir -p "$(dirname "$RUN0_NOPASSWD_FILE")"
    sudo install -m 0644 -o root -g root "$RUN0_RULE_TMP" "$RUN0_NOPASSWD_FILE"
    sudo systemctl try-restart polkit 2>/dev/null || true
    rm -f "$RUN0_RULE_TMP"
    SUDO_READY=1
else
    sudo -v

    (
        set +e
        trap - ERR
        while true; do
            sudo -n true
            sleep 60
            kill -0 "$$" 2>/dev/null || exit
        done
    ) &
    SUDO_KEEPALIVE_PID=$!

    if command -v visudo >/dev/null 2>&1; then
        SUDOERS_TMP="$(mktemp)"
        echo "$CURRENT_USER ALL=(ALL) NOPASSWD: ALL" > "$SUDOERS_TMP"
        if sudo visudo -cf "$SUDOERS_TMP" &>/dev/null; then
            sudo mkdir -p /etc/sudoers.d
            sudo install -m 0440 -o root -g root "$SUDOERS_TMP" /etc/sudoers.d/99-temp-installer
        else
            rm -f "$SUDOERS_TMP"
            log_err "Nieprawidłowa składnia reguły sudoers - przerywam." "Invalid sudoers rule syntax - aborting."
            exit 1
        fi
        rm -f "$SUDOERS_TMP"
    fi
    SUDO_READY=1
fi

printf '\033[?7l' >&3

show_progress 0 $TOTAL_STEPS "$MSG_PREP"

# ==========================================
# 2. WYKRYWANIE DYSTRYBUCJI I INSTALACJA PAKIETÓW
# ==========================================
disable_packagekit

detect_distro() {
    local id_like=""
    if [[ -f /etc/os-release ]]; then
        . /etc/os-release
        id_like="${ID:-} ${ID_LIKE:-}"
        id_like="${id_like,,}"
    fi
    case " $id_like " in
        *arch*) echo "arch" ;;
        *void*) echo "void" ;;
        *debian*|*ubuntu*) echo "debian" ;;
        *opensuse*|*suse*) echo "opensuse" ;;
        *fedora*|*rhel*) echo "fedora" ;;
        *) echo "unknown" ;;
    esac
}
DISTRO_ID="$(detect_distro)"

pkg_installed() {
    case "$DISTRO_ID" in
        arch)            pacman -Qq "$1" &>/dev/null ;;
        void)            xbps-query "$1" &>/dev/null ;;
        fedora|opensuse) rpm -q --quiet "$1" &>/dev/null ;;
        debian)          [[ "$(dpkg-query -W -f='${db:Status-Abbrev}' "$1" 2>/dev/null)" == ii* ]] ;;
        *)               return 1 ;;
    esac
}

case "$DISTRO_ID" in
    arch)
        wait_for_pkg_lock
        sudo pacman -Syu --noconfirm || true
        PKG_INSTALL_CMD=(sudo pacman -S --noconfirm --needed)
        HYPR_PKGS=(hyprland waybar wofi mako kitty dolphin xdg-desktop-portal-hyprland hyprpolkitagent xorg-xwayland wl-clipboard ttf-jetbrains-mono-nerd ttf-dejavu hyprpaper hyprlock hypridle grim slurp pavucontrol brightnessctl swayosd ufw bluedevil kio-admin kate dolphin-plugins spectacle gwenview okular ark resources kcalc bluez bluez-utils blueman gtk4-layer-shell cliphist qt6ct breeze plasma-integration sddm qt6-declarative xorg-server)
        ;;
    void)
        wait_for_pkg_lock
        sudo xbps-install -Suy xbps || true
        sudo xbps-install -Suy || true
        PKG_INSTALL_CMD=(sudo xbps-install -y)
        HYPR_PKGS=(dbus elogind polkit NetworkManager hyprland waybar wofi mako kitty dolphin xdg-desktop-portal-hyprland hyprpolkitagent xorg-server-xwayland wl-clipboard nerd-fonts-ttf dejavu-fonts-ttf hyprpaper hyprlock hypridle grim slurp pavucontrol brightnessctl swayosd ufw bluedevil kio-admin kate dolphin-plugins spectacle gwenview okular ark resources kcalc bluez blueman gtk4-layer-shell cliphist qt6ct breeze plasma-integration sddm qt6-declarative xorg-minimal)
        ;;
    debian)
        wait_for_pkg_lock
        sudo apt-get update -yq >/dev/null 2>&1 || true
        sudo apt-get upgrade -yq >/dev/null 2>&1 || true
        PKG_INSTALL_CMD=(sudo apt-get install -yq)
        HYPR_PKGS=(hyprland waybar wofi mako-notifier kitty dolphin xdg-desktop-portal-hyprland hyprpolkitagent xwayland wl-clipboard fonts-dejavu fonts-nerd-symbols fonts-font-awesome hyprpaper hyprlock hypridle grim slurp pavucontrol brightnessctl swayosd ufw bluedevil kio-admin kate dolphin-plugins kde-spectacle gwenview okular ark resources kcalc bluez blueman libgtk4-layer-shell0 cliphist qt6ct breeze plasma-integration sddm qml6-module-qtquick qml6-module-qtquick-controls qml6-module-qtquick-layouts qml6-module-qtquick-window qml6-module-qtquick-templates xserver-xorg)
        ;;
    opensuse)
        wait_for_pkg_lock
        sudo zypper -nq refresh || true
        PKG_INSTALL_CMD=(sudo zypper -nq install -y)
        HYPR_PKGS=(hyprland waybar wofi mako kitty dolphin xdg-desktop-portal-hyprland hyprpolkitagent xwayland wl-clipboard dejavu-fonts symbols-only-nerd-fonts hyprpaper hyprlock hypridle grim slurp pavucontrol brightnessctl swayosd ufw bluedevil6 kio-admin6 kate dolphin-plugins spectacle gwenview okular ark resources kcalc bluez blueman gtk4-layer-shell cliphist qt6ct breeze6 plasma6-integration-plugin sddm sddm-qt6 qt6-declarative-imports xorg-x11-server)
        ;;
    fedora)
        wait_for_pkg_lock
        sudo dnf upgrade -yq --refresh || true
        PKG_INSTALL_CMD=(sudo dnf install -yq)
        HYPR_PKGS=(hyprland waybar wofi mako kitty dolphin xdg-desktop-portal-hyprland hyprpolkitagent xorg-x11-server-Xwayland wl-clipboard dejavu-sans-fonts fontawesome-fonts-all hyprpaper hyprlock hypridle grim slurp pavucontrol brightnessctl swayosd ufw bluedevil kio-admin kate dolphin-plugins spectacle gwenview okular ark resources kcalc bluez blueman gtk4-layer-shell cliphist qt6ct plasma-breeze plasma-integration sddm qt6-qtdeclarative xorg-x11-server-Xorg)
        ;;
    *)
        PKG_INSTALL_CMD=()
        HYPR_PKGS=()
        log_warn "Nierozpoznana dystrybucja ($DISTRO_ID) - pomijam instalację pakietów." \
                 "Unrecognized distribution ($DISTRO_ID) - skipping package installation."
        FAILED_PACKAGES+=(hyprland waybar wofi mako kitty dolphin sddm)
        ;;
esac

if [[ ${#HYPR_PKGS[@]} -gt 0 ]]; then
    wait_for_pkg_lock
    for pkg in "${HYPR_PKGS[@]}"; do
        pkg_installed "$pkg" && continue
        "${PKG_INSTALL_CMD[@]}" "$pkg" || FAILED_PACKAGES+=("$pkg")
    done
fi

show_progress 1 $TOTAL_STEPS "$MSG_INSTALL"

# ==========================================
# 3. KOPIOWANIE PLIKÓW KONFIGURACYJNYCH
# ==========================================
mkdir -p ~/.config/hypr ~/.config/waybar

if [ -f /usr/share/hypr/hyprland.lua ]; then
    cp /usr/share/hypr/hyprland.lua ~/.config/hypr/hyprland.lua
fi

safe_copy_dir() {
    local src="$1" dst="$2"
    if [[ -d "$src" ]] && [[ "$(realpath "$src" 2>/dev/null)" != "$(realpath "$dst" 2>/dev/null)" ]]; then
        mkdir -p "$dst" 2>/dev/null || return 0
        cp -af "$src/." "$dst/" 2>/dev/null || true
    fi
    return 0
}

safe_copy_dir "$SCRIPT_DIR/.config" "$HOME/.config"
safe_copy_dir "$SCRIPT_DIR/.local" "$HOME/.local"

if [[ -f "$SCRIPT_DIR/wallpaper.jpg" ]]; then
    mkdir -p "$(dirname "$wallpaper_PATH")" 2>/dev/null || true
    cp -af "$SCRIPT_DIR/wallpaper.jpg" "$wallpaper_PATH" 2>/dev/null || true
    chmod 644 "$wallpaper_PATH" 2>/dev/null || true
else
    log_warn "Brak $SCRIPT_DIR/wallpaper.jpg - pomijam kopiowanie tapety." \
             "Missing $SCRIPT_DIR/wallpaper.jpg - skipping wallpaper copy."
fi

show_progress 2 $TOTAL_STEPS "$MSG_OPTIMIZE"

command -v fc-cache >/dev/null 2>&1 && sudo fc-cache -f >/dev/null 2>&1 || true
restore_packagekit

show_progress 3 $TOTAL_STEPS "$MSG_OPTIMIZE"

# ==========================================
# 4. USTAWIENIE TAPETY PULPITOWEJ I IKON
# ==========================================
if [[ -f "$wallpaper_PATH" ]]; then
    cat > ~/.config/hypr/hyprpaper.conf <<EOF
splash = false

wallpaper {
    monitor =
    path = $wallpaper_PATH
    fit_mode = cover
}
EOF
fi

mkdir -p ~/.config/gtk-3.0 ~/.config/gtk-4.0
for f in ~/.config/gtk-3.0/settings.ini ~/.config/gtk-4.0/settings.ini; do
    if [[ -f "$f" ]] && grep -q '^gtk-icon-theme-name=' "$f"; then
        sed -i 's/^gtk-icon-theme-name=.*/gtk-icon-theme-name=Spox/' "$f"
    elif [[ -f "$f" ]]; then
        printf '\ngtk-icon-theme-name=Spox\n' >> "$f"
    else
        printf '[Settings]\ngtk-icon-theme-name=Spox\n' > "$f"
    fi
done
gsettings set org.gnome.desktop.interface icon-theme 'Spox' 2>/dev/null || true

show_progress 4 $TOTAL_STEPS "$MSG_OPTIMIZE"

# ==========================================
# 5. KONFIGURACJA EKRANU LOGOWANIA (SDDM)
# ==========================================
set_ini_key() {
    local file="$1" section="$2" key="$3" value="$4"
    local tmp_ini
    tmp_ini="$(mktemp)"
    sudo mkdir -p "$(dirname "$file")"
    sudo touch "$file"

    sudo awk -v sec="$section" -v k="$key" -v v="$value" '
        BEGIN { in_sec = 0; found_sec = 0; updated = 0 }
        /^[[:space:]]*\[.*\][[:space:]]*$/ {
            if (in_sec && !updated) {
                print k "=" v
                updated = 1
            }
            line_sec = $0
            sub(/^[[:space:]]*\[/, "", line_sec)
            sub(/\][[:space:]]*$/, "", line_sec)
            if (line_sec == sec) {
                in_sec = 1
                found_sec = 1
            } else {
                in_sec = 0
            }
            print
            next
        }
        {
            if (in_sec && $0 ~ "^[[:space:]]*" k "[[:space:]]*=") {
                if (!updated) {
                    print k "=" v
                    updated = 1
                }
                next
            }
            print
        }
        END {
            if (!found_sec) {
                if (NR > 0) print ""
                print "[" sec "]"
                print k "=" v
            } else if (in_sec && !updated) {
                print k "=" v
            }
        }
    ' "$file" > "$tmp_ini"

    sudo install -m 644 -o root -g root "$tmp_ini" "$file"
    rm -f "$tmp_ini"
}

if command -v sddm >/dev/null 2>&1; then
    SDDM_THEME_NAME="hypr"
    SDDM_THEME_DIR="/usr/share/sddm/themes/$SDDM_THEME_NAME"
    SDDM_THEME_TMP="$(mktemp -d)"
    LOGIN_WALLPAPER_OK=0

    if [[ -f "$SCRIPT_DIR/login-wallpaper.png" ]]; then
        LOGIN_WALLPAPER_OK=1
        sudo mkdir -p "$(dirname "$LOGIN_WALLPAPER_PATH")" 2>/dev/null || LOGIN_WALLPAPER_OK=0
        if [[ "$LOGIN_WALLPAPER_OK" -eq 1 ]]; then
            sudo install -m 644 -o root -g root "$SCRIPT_DIR/login-wallpaper.png" "$LOGIN_WALLPAPER_PATH" 2>/dev/null || LOGIN_WALLPAPER_OK=0
        fi
        if [[ "$LOGIN_WALLPAPER_OK" -eq 1 ]]; then
            command -v restorecon >/dev/null 2>&1 && sudo restorecon "$LOGIN_WALLPAPER_PATH" 2>/dev/null || true
        fi
    else
        log_warn "Brak $SCRIPT_DIR/login-wallpaper.png - pomijam tapetę ekranu logowania." \
                 "Missing $SCRIPT_DIR/login-wallpaper.png - skipping login wallpaper."
    fi

    SDDM_BG=""
    [[ "$LOGIN_WALLPAPER_OK" -eq 1 ]] && SDDM_BG="$LOGIN_WALLPAPER_PATH"

    cat > "$SDDM_THEME_TMP/metadata.desktop" <<EOF
[SddmGreeterTheme]
Name=Hypr
Description=Hyprland login theme
Author=install.sh
Version=1.0
Type=sddm-theme
MainScript=Main.qml
ConfigFile=theme.conf
Theme-Id=$SDDM_THEME_NAME
Theme-API=2.0
QtVersion=6
EOF

    cat > "$SDDM_THEME_TMP/theme.conf" <<EOF
[General]
background=$SDDM_BG
backgroundColor=#11111b
overlayColor=#11111b
overlayOpacity=0.35
panelColor=#e61e1e2e
fieldColor=#313244
accentColor=#89b4fa
textColor=#cdd6f4
mutedColor=#a6adc8
errorColor=#f38ba8
fontFamily=DejaVu Sans
fontSize=14
clockSize=96
dateSize=22
radius=14
panelWidth=380
timeFormat=HH:mm
dateFormat=dddd, d MMMM yyyy
loginText=$(_pick_msg "Zaloguj" "Log in")
passwordText=$(_pick_msg "Hasło" "Password")
failedText=$(_pick_msg "Logowanie nie powiodło się" "Login failed")
shutdownText=$(_pick_msg "Wyłącz" "Shut down")
rebootText=$(_pick_msg "Restart" "Reboot")
sessionText=$(_pick_msg "Sesja" "Session")
EOF

    cat > "$SDDM_THEME_TMP/Main.qml" <<'EOF'
import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: config.backgroundColor

    readonly property string fontName: config.fontFamily
    readonly property int baseSize: Number(config.fontSize)
    readonly property int cornerRadius: Number(config.radius)

    function doLogin() {
        errorLabel.visible = false
        sddm.login(userBox.currentText, password.text, sessionBox.currentIndex)
    }

    Image {
        anchors.fill: parent
        source: config.background
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: source != ""
    }

    Rectangle {
        anchors.fill: parent
        color: config.overlayColor
        opacity: Number(config.overlayOpacity)
    }

    Timer {
        id: clockTimer
        property date now: new Date()
        interval: 1000
        running: true
        repeat: true
        onTriggered: now = new Date()
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.10
        spacing: 6

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatTime(clockTimer.now, config.timeFormat)
            color: config.textColor
            font.family: root.fontName
            font.pixelSize: Number(config.clockSize)
            font.bold: true
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDate(clockTimer.now, config.dateFormat)
            color: config.mutedColor
            font.family: root.fontName
            font.pixelSize: Number(config.dateSize)
        }
    }

    Rectangle {
        id: panel
        width: Number(config.panelWidth)
        height: form.implicitHeight + 56
        anchors.centerIn: parent
        anchors.verticalCenterOffset: root.height * 0.08
        radius: root.cornerRadius
        color: config.panelColor
        border.color: config.accentColor
        border.width: 1

        ColumnLayout {
            id: form
            anchors.fill: parent
            anchors.margins: 28
            spacing: 14

            ComboBox {
                id: userBox
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                model: userModel
                textRole: "name"
                currentIndex: userModel.lastIndex
                font.family: root.fontName
                font.pixelSize: root.baseSize

                contentItem: Text {
                    leftPadding: 14
                    text: userBox.displayText
                    color: config.textColor
                    font: userBox.font
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
                background: Rectangle {
                    radius: root.cornerRadius - 4
                    color: config.fieldColor
                    border.color: userBox.activeFocus ? config.accentColor : "transparent"
                    border.width: 1
                }
                delegate: ItemDelegate {
                    width: userBox.width
                    highlighted: userBox.highlightedIndex === index
                    contentItem: Text {
                        text: model.name
                        color: config.textColor
                        font: userBox.font
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        color: highlighted ? config.accentColor : config.fieldColor
                        opacity: highlighted ? 0.35 : 1
                    }
                }
                popup: Popup {
                    y: userBox.height + 4
                    width: userBox.width
                    implicitHeight: contentItem.implicitHeight
                    padding: 0
                    contentItem: ListView {
                        clip: true
                        implicitHeight: contentHeight
                        model: userBox.popup.visible ? userBox.delegateModel : null
                    }
                    background: Rectangle {
                        radius: root.cornerRadius - 4
                        color: config.fieldColor
                        border.color: config.accentColor
                        border.width: 1
                    }
                }
            }

            TextField {
                id: password
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                echoMode: TextInput.Password
                placeholderText: config.passwordText
                placeholderTextColor: config.mutedColor
                color: config.textColor
                font.family: root.fontName
                font.pixelSize: root.baseSize
                leftPadding: 14
                focus: true
                background: Rectangle {
                    radius: root.cornerRadius - 4
                    color: config.fieldColor
                    border.color: password.activeFocus ? config.accentColor : "transparent"
                    border.width: 1
                }
                Keys.onReturnPressed: root.doLogin()
                Keys.onEnterPressed: root.doLogin()
            }

            Text {
                id: errorLabel
                Layout.fillWidth: true
                visible: false
                text: config.failedText
                color: config.errorColor
                font.family: root.fontName
                font.pixelSize: root.baseSize - 1
                horizontalAlignment: Text.AlignHCenter
            }

            ComboBox {
                id: sessionBox
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                model: sessionModel
                textRole: "name"
                currentIndex: sessionModel.lastIndex
                font.family: root.fontName
                font.pixelSize: root.baseSize - 1

                contentItem: Text {
                    leftPadding: 14
                    text: config.sessionText + ": " + sessionBox.displayText
                    color: config.mutedColor
                    font: sessionBox.font
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
                background: Rectangle {
                    radius: root.cornerRadius - 4
                    color: "transparent"
                    border.color: config.mutedColor
                    border.width: 1
                }
                delegate: ItemDelegate {
                    width: sessionBox.width
                    highlighted: sessionBox.highlightedIndex === index
                    contentItem: Text {
                        text: model.name
                        color: config.textColor
                        font: sessionBox.font
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        color: highlighted ? config.accentColor : config.fieldColor
                        opacity: highlighted ? 0.35 : 1
                    }
                }
                popup: Popup {
                    y: sessionBox.height + 4
                    width: sessionBox.width
                    implicitHeight: contentItem.implicitHeight
                    padding: 0
                    contentItem: ListView {
                        clip: true
                        implicitHeight: contentHeight
                        model: sessionBox.popup.visible ? sessionBox.delegateModel : null
                    }
                    background: Rectangle {
                        radius: root.cornerRadius - 4
                        color: config.fieldColor
                        border.color: config.accentColor
                        border.width: 1
                    }
                }
            }

            Button {
                id: loginButton
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                text: config.loginText
                font.family: root.fontName
                font.pixelSize: root.baseSize
                font.bold: true
                contentItem: Text {
                    text: loginButton.text
                    color: config.backgroundColor
                    font: loginButton.font
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: root.cornerRadius - 4
                    color: config.accentColor
                    opacity: loginButton.down ? 0.7 : (loginButton.hovered ? 0.9 : 1)
                }
                onClicked: root.doLogin()
            }
        }
    }

    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 24
        spacing: 12

        Button {
            id: rebootButton
            visible: sddm.canReboot
            text: config.rebootText
            font.family: root.fontName
            font.pixelSize: root.baseSize - 1
            contentItem: Text {
                text: rebootButton.text
                color: config.textColor
                font: rebootButton.font
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: root.cornerRadius - 4
                color: config.panelColor
                border.color: rebootButton.hovered ? config.accentColor : "transparent"
                border.width: 1
            }
            onClicked: sddm.reboot()
        }

        Button {
            id: shutdownButton
            visible: sddm.canPowerOff
            text: config.shutdownText
            font.family: root.fontName
            font.pixelSize: root.baseSize - 1
            contentItem: Text {
                text: shutdownButton.text
                color: config.textColor
                font: shutdownButton.font
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: root.cornerRadius - 4
                color: config.panelColor
                border.color: shutdownButton.hovered ? config.errorColor : "transparent"
                border.width: 1
            }
            onClicked: sddm.powerOff()
        }
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            errorLabel.visible = true
            password.text = ""
            password.forceActiveFocus()
        }
    }

    Component.onCompleted: password.forceActiveFocus()
}
EOF

    sudo install -d -m 755 -o root -g root "$SDDM_THEME_DIR"
    sudo install -m 644 -o root -g root "$SDDM_THEME_TMP/metadata.desktop" "$SDDM_THEME_DIR/metadata.desktop"
    sudo install -m 644 -o root -g root "$SDDM_THEME_TMP/theme.conf" "$SDDM_THEME_DIR/theme.conf"
    sudo install -m 644 -o root -g root "$SDDM_THEME_TMP/Main.qml" "$SDDM_THEME_DIR/Main.qml"
    rm -rf "$SDDM_THEME_TMP"
    command -v restorecon >/dev/null 2>&1 && sudo restorecon -R "$SDDM_THEME_DIR" 2>/dev/null || true

    SDDM_CURSOR=""
    for candidate in breeze_cursors Breeze_Snow Adwaita; do
        if [[ -d "/usr/share/icons/$candidate" ]]; then
            SDDM_CURSOR="$candidate"
            break
        fi
    done

    SDDM_CONF="/etc/sddm.conf.d/10-hypr.conf"
    sudo rm -f "$SDDM_CONF"
    set_ini_key "$SDDM_CONF" "General" "InputMethod" ""
    set_ini_key "$SDDM_CONF" "General" "Numlock" "on"
    set_ini_key "$SDDM_CONF" "Theme" "Current" "$SDDM_THEME_NAME"
    set_ini_key "$SDDM_CONF" "Theme" "ThemeDir" "/usr/share/sddm/themes"
    set_ini_key "$SDDM_CONF" "Theme" "Font" "DejaVu Sans,12"
    set_ini_key "$SDDM_CONF" "Theme" "CursorSize" "24"
    [[ -n "$SDDM_CURSOR" ]] && set_ini_key "$SDDM_CONF" "Theme" "CursorTheme" "$SDDM_CURSOR"
    set_ini_key "$SDDM_CONF" "Users" "RememberLastUser" "true"
    set_ini_key "$SDDM_CONF" "Users" "RememberLastSession" "true"

    HYPR_SESSION_FILE=""
    for candidate in /usr/share/wayland-sessions/hyprland.desktop /usr/share/wayland-sessions/hyprland-uwsm.desktop; do
        if [[ -f "$candidate" ]]; then
            HYPR_SESSION_FILE="$candidate"
            break
        fi
    done
    if [[ -n "$HYPR_SESSION_FILE" ]]; then
        sudo install -d -m 755 /var/lib/sddm
        printf '[Last]\nSession=%s\nUser=%s\n' "$HYPR_SESSION_FILE" "$CURRENT_USER" | sudo tee /var/lib/sddm/state.conf >/dev/null
        id -u sddm &>/dev/null && sudo chown -R sddm:sddm /var/lib/sddm 2>/dev/null || true
    fi

    if [[ "$DISTRO_ID" != "void" ]] && command -v systemctl >/dev/null 2>&1; then
        sudo systemctl enable --force sddm.service || true
        sudo systemctl set-default graphical.target || true
    fi
fi

show_progress 5 $TOTAL_STEPS "$MSG_OPTIMIZE"

show_progress 6 $TOTAL_STEPS "$MSG_FINALIZE"
printf '\n\n' >&3

if [[ ${#FAILED_PACKAGES[@]} -gt 0 ]]; then
    log_warn "Nie udało się zainstalować: ${FAILED_PACKAGES[*]}. Sprawdź log: $LOG_FILE" \
             "Failed to install: ${FAILED_PACKAGES[*]}. Check the log: $LOG_FILE"
fi

if [[ "$SCRIPT_LANG" == "pl" ]]; then
    echo -e "${SUCCESS}[OK] KONFIGURACJA ZAKOŃCZONA SUKCESEM!${NC}" >&3
else
    echo -e "${SUCCESS}[OK] CONFIGURATION COMPLETED SUCCESSFULLY!${NC}" >&3
fi

if [[ "$DISTRO_ID" == "void" ]]; then
    for svc in dhcpcd wpa_supplicant lightdm gdm greetd; do
        if [[ -L "/var/service/$svc" ]]; then
            sudo rm -f "/var/service/$svc" || true
        fi
    done
    for svc in dbus elogind NetworkManager sddm; do
        if [[ -d "/etc/sv/$svc" && ! -e "/var/service/$svc" ]]; then
            sudo ln -s "/etc/sv/$svc" "/var/service/$svc" || true
        fi
    done
fi

# ==========================================
# 6. ZAKOŃCZENIE I SPRZĄTANIE
# ==========================================
DO_REBOOT=1
exit 0
