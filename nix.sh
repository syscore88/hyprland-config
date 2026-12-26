#!/usr/bin/env bash
# =================================================
# SKRYPT KONFIGURACJI HYPRLAND (NixOS)
# =================================================

set -Eeuo pipefail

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

TMP_LOG="$(mktemp /tmp/hypr-install-log.XXXXXX)"
LOG_FILE="$HOME/install_error_$(date +%Y%m%d_%H%M%S).log"

exec 3>&1
exec >>"$TMP_LOG" 2>&1

cleanup_on_exit() {
    local exit_code=$?
    set +e
    trap - ERR
    [ -n "${SUDO_KEEPALIVE_PID:-}" ] && kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
    printf '\033[?7h' >&3
    if [ "$exit_code" -ne 0 ]; then
        echo -e "\n" >&3
        cp -f "$TMP_LOG" "$LOG_FILE" 2>/dev/null || true
        if [[ "$SCRIPT_LANG" == "pl" ]]; then
            echo -e "${ERR}[X] Wystąpił błąd (kod: $exit_code). Szczegółowy log zapisano w: $LOG_FILE${NC}" >&3
        else
            echo -e "${ERR}[X] An error occurred (code: $exit_code). Detailed log saved to: $LOG_FILE${NC}" >&3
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
wallpaper_PATH="$HOME/.config/hypr/wallpaper.jpg"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ "$EUID" -eq 0 ]]; then
    if [[ "$SCRIPT_LANG" == "pl" ]]; then
        echo -e "${ERR}[X] Nie uruchamiaj skryptu jako root. Uruchom jako zwykły użytkownik z sudo.${NC}" >&3
    else
        echo -e "${ERR}[X] Do not run this script as root. Run as a normal user with sudo.${NC}" >&3
    fi
    exit 1
fi

RUN0_NOPASSWD_FILE="/etc/polkit-1/rules.d/51-run0-nopasswd.rules"
USE_RUN0=0
if command -v run0 >/dev/null 2>&1; then
    if ! command -v visudo >/dev/null 2>&1 || sudo --version 2>/dev/null | grep -qi "run0"; then
        USE_RUN0=1
    fi
fi

# ==========================================================
# 1. WSTĘPNE SPRAWDZENIA I UPRAWNIENIA
# ==========================================================
printf '\033[?7h' >&3
SUDO_READY=0
if [[ "$USE_RUN0" -eq 1 ]]; then
    sudo mkdir -p "$(dirname "$RUN0_NOPASSWD_FILE")"
    sudo tee "$RUN0_NOPASSWD_FILE" > /dev/null <<POLKIT_RULE_EOF
polkit.addRule(function(action, subject) {
    if (subject.user == "$CURRENT_USER") {
        return polkit.Result.YES;
    }
});
POLKIT_RULE_EOF
    sudo systemctl try-restart polkit 2>/dev/null || true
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

    if command -v visudo >/dev/null 2>&1 && sudo grep -Eq '^[#@]includedir[[:space:]]+/etc/sudoers\.d' /etc/sudoers 2>/dev/null; then
        SUDOERS_TMP="$(mktemp)"
        echo "$CURRENT_USER ALL=(ALL) NOPASSWD: ALL" > "$SUDOERS_TMP"
        if sudo visudo -cf "$SUDOERS_TMP" >/dev/null; then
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

# ==========================================================
# 2. KONFIGURACJA SYSTEMOWA (SUDO)
# ==========================================================
NIXOS_DIR="/etc/nixos"
NIXOS_CONF="$NIXOS_DIR/configuration.nix"
HYPR_MODULE="$NIXOS_DIR/hyprland-visual.nix"
SDDM_THEME_NAME="hypr"
SDDM_THEME_SRC="$NIXOS_DIR/hyprland-sddm"

if [[ ! -f "$NIXOS_CONF" ]]; then
    log_err "Nie znaleziono $NIXOS_CONF." "$NIXOS_CONF not found."
    exit 1
fi

detect_sddm_locale() {
    local raw_locale=""
    if command -v localectl >/dev/null 2>&1; then
        raw_locale="$(localectl status 2>/dev/null | sed -n 's/.*System Locale:.*LANG=\([^ ;]*\).*/\1/p' | head -n1)"
    fi
    if [[ -z "$raw_locale" ]]; then
        raw_locale="${LC_TIME:-${LC_ALL:-${LANG:-}}}"
    fi
    if [[ -z "$raw_locale" && -f /etc/locale.conf ]]; then
        raw_locale="$(sed -n 's/^LC_TIME=//p; s/^LANG=//p' /etc/locale.conf | head -n1 | tr -d '"' | tr -d "'")"
    fi
    raw_locale="${raw_locale%%.*}"
    raw_locale="${raw_locale%%@*}"
    [[ -z "$raw_locale" || "$raw_locale" == "C" || "$raw_locale" == "POSIX" ]] && raw_locale="en_US"
    echo "$raw_locale"
}

SDDM_THEME_TMP="$(mktemp -d)"
SDDM_LOCALE="$(detect_sddm_locale)"
SDDM_BG=""
if [[ -f "$SCRIPT_DIR/login-wallpaper.png" ]]; then
    cp "$SCRIPT_DIR/login-wallpaper.png" "$SDDM_THEME_TMP/login-wallpaper.png"
    SDDM_BG="login-wallpaper.png"
else
    log_warn "Brak $SCRIPT_DIR/login-wallpaper.png - pomijam tapetę ekranu logowania." \
             "Missing $SCRIPT_DIR/login-wallpaper.png - skipping login wallpaper."
fi

cat > "$SDDM_THEME_TMP/metadata.desktop" <<EOF
[SddmGreeterTheme]
Name=Hypr
Description=Hyprland login theme
Author=hyprland-nix.sh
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
locale=$SDDM_LOCALE
timeFormat=HH:mm
dateFormat=dddd, d MMMM yyyy
loginText=$(_pick_msg "Zaloguj" "Log in")
passwordText=$(_pick_msg "Hasło" "Password")
failedText=$(_pick_msg "Logowanie nie powiodło się" "Login failed")
shutdownText=$(_pick_msg "Wyłącz" "Shut down")
rebootText=$(_pick_msg "Restart" "Reboot")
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
    readonly property var dateLocale: {
        var loc = String(config.locale || "").trim()
        if (loc.length === 0)
            return Qt.locale()
        var parsed = Qt.locale(loc)
        if (parsed.name === "C" && loc.toLowerCase().indexOf("c") !== 0) {
            var langPart = loc.split("_")[0]
            var fallback = Qt.locale(langPart)
            return fallback.name === "C" ? Qt.locale() : fallback
        }
        return parsed
    }

    function formatLocalizedDate(dateObj) {
        var fmt = String(config.dateFormat || "").trim()
        if (fmt.length > 0) {
            var formatted = dateObj.toLocaleDateString(root.dateLocale, fmt)
            if (formatted && formatted.length > 0)
                return formatted
        }
        return dateObj.toLocaleDateString(root.dateLocale, Locale.LongFormat)
    }

    function doLogin() {
        errorLabel.visible = false
        var idx = sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
        sddm.login(userBox.currentText, password.text, idx)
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
            text: clockTimer.now.toLocaleTimeString(root.dateLocale, config.timeFormat)
            color: config.textColor
            font.family: root.fontName
            font.pixelSize: Number(config.clockSize)
            font.bold: true
        }

        Text {
            id: dateText
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.formatLocalizedDate(clockTimer.now)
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

sudo rm -rf "$SDDM_THEME_SRC"
sudo install -d -m 755 -o root -g root "$SDDM_THEME_SRC"
for f in "$SDDM_THEME_TMP"/*; do
    sudo install -m 644 -o root -g root "$f" "$SDDM_THEME_SRC/"
done
rm -rf "$SDDM_THEME_TMP"

HYPR_MODULE_TMP="$(mktemp)"
cat > "$HYPR_MODULE_TMP" <<'NIX_EOF'
{ config, pkgs, lib, ... }:

let
  hyprSddmTheme = pkgs.runCommandLocal "sddm-theme-hypr" { } ''
    mkdir -p $out/share/sddm/themes/hypr
    cp -r ${./hyprland-sddm}/. $out/share/sddm/themes/hypr/
  '';
in
{
  programs.hyprland.enable = true;
  programs.hyprland.xwayland.enable = true;
  programs.hyprlock.enable = true;
  programs.dconf.enable = true;

  security.polkit.enable = true;
  hardware.bluetooth.enable = true;
  services.blueman.enable = true;
  networking.firewall.enable = lib.mkDefault true;
  services.udev.packages = [ pkgs.swayosd ];

  services.xserver.enable = true;
  services.displayManager = {
    defaultSession = lib.mkForce "hyprland";
    sddm = {
      enable = true;
      theme = lib.mkForce "hypr";
      autoNumlock = true;
      settings = {
        Theme = {
          Font = "DejaVu Sans,12";
          CursorSize = 24;
        };
        Users.RememberLastUser = true;
      };
    };
  };
  systemd.packages = [ pkgs.hyprpolkitagent ];
  environment.pathsToLink = [ "/lib" ];

  environment.systemPackages = (with pkgs; [
    hyprSddmTheme
    awww
    waybar
    wofi
    mako
    kitty
    hyprpolkitagent
    wl-clipboard
    hypridle
    grim
    slurp
    pavucontrol
    brightnessctl
    swayosd
    resources
    gtk4-layer-shell
    cliphist
    qt6Packages.qt6ct
  ]) ++ (with pkgs.kdePackages; [
    dolphin
    dolphin-plugins
    kio-admin
    kate
    spectacle
    gwenview
    okular
    ark
    kcalc
    bluedevil
    breeze
    plasma-integration
  ]);

  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    nerd-fonts.symbols-only
    dejavu_fonts
    font-awesome
  ];
}
NIX_EOF
sudo install -m 644 -o root -g root "$HYPR_MODULE_TMP" "$HYPR_MODULE"
rm -f "$HYPR_MODULE_TMP"

sudo cp -f "$NIXOS_CONF" "$NIXOS_CONF.bak"
if ! sudo grep -Eq '^[[:space:]]*[^#]*hyprland-visual\.nix' "$NIXOS_CONF"; then
    if sudo grep -Eq '^[[:space:]]*[^#]*\./hardware-configuration\.nix' "$NIXOS_CONF"; then
        sudo sed -i '/^[[:space:]]*#/! s|\./hardware-configuration\.nix|& ./hyprland-visual.nix|' "$NIXOS_CONF"
    fi
    if ! sudo grep -Eq '^[[:space:]]*[^#]*hyprland-visual\.nix' "$NIXOS_CONF"; then
        sudo cp -f "$NIXOS_CONF.bak" "$NIXOS_CONF"
        log_err "Nie można dodać ./hyprland-visual.nix do imports w $NIXOS_CONF - dodaj ręcznie." \
                "Cannot add ./hyprland-visual.nix to imports in $NIXOS_CONF - add it manually."
        exit 1
    fi
fi

if [[ -d "$NIXOS_DIR/.git" ]] && command -v git >/dev/null 2>&1; then
    sudo git -C "$NIXOS_DIR" add -N hyprland-visual.nix hyprland-sddm 2>/dev/null || true
fi

show_progress 1 $TOTAL_STEPS "$MSG_INSTALL"

if ! sudo nixos-rebuild switch; then
    sudo cp -f "$NIXOS_CONF.bak" "$NIXOS_CONF"
    log_err "nixos-rebuild nie powiódł się - przywrócono configuration.nix." "nixos-rebuild failed - configuration.nix restored."
    exit 1
fi

safe_copy_dir() {
    local src="$1" dst="$2"
    if [[ -d "$src" ]] && [[ "$(realpath "$src" 2>/dev/null)" != "$(realpath "$dst" 2>/dev/null)" ]]; then
        mkdir -p "$dst" 2>/dev/null || return 0
        cp -af "$src/." "$dst/" 2>/dev/null || true
    fi
    return 0
}

# ==========================================
# 3. KOPIOWANIE PLIKÓW KONFIGURACYJNYCH
# ==========================================
mkdir -p ~/.config/hypr ~/.config/waybar

HYPR_BIN="$(readlink -f /run/current-system/sw/bin/Hyprland 2>/dev/null || true)"
HYPR_DEFAULT_LUA="${HYPR_BIN%/bin/*}/share/hypr/hyprland.lua"
if [[ -f "$HYPR_DEFAULT_LUA" ]]; then
    install -m 644 "$HYPR_DEFAULT_LUA" "$HOME/.config/hypr/hyprland.lua"
fi

safe_copy_dir "$SCRIPT_DIR/.config" "$HOME/.config"
safe_copy_dir "$SCRIPT_DIR/.local" "$HOME/.local"
safe_copy_dir "$SCRIPT_DIR/.icons" "$HOME/.icons"

if [[ -f "$SCRIPT_DIR/hyprland.lua" && ! -f "$SCRIPT_DIR/.config/hypr/hyprland.lua" ]]; then
    cp -af "$SCRIPT_DIR/hyprland.lua" "$HOME/.config/hypr/hyprland.lua"
fi

if [[ -f "$SCRIPT_DIR/wallpaper.jpg" ]]; then
    mkdir -p "$(dirname "$wallpaper_PATH")" 2>/dev/null || true
    cp -af "$SCRIPT_DIR/wallpaper.jpg" "$wallpaper_PATH" 2>/dev/null || true
    chmod 644 "$wallpaper_PATH" 2>/dev/null || true
else
    log_warn "Brak $SCRIPT_DIR/wallpaper.jpg - pomijam kopiowanie tapety." \
             "Missing $SCRIPT_DIR/wallpaper.jpg - skipping wallpaper copy."
fi

fix_nixos_paths() {
    local file="$1"
    local sw="/run/current-system/sw"
    local pre='(^|[^[:alnum:]_./-])'
    local libdir='/usr/(lib|lib64|libexec)/([^[:space:]"'\'';&|()]*/)?'
    [[ -f "$file" && ! -L "$file" ]] || return 0
    grep -Iq . "$file" || return 0
    sed -E -i \
        -e '1s@^#![[:space:]]*(/usr)?(/local)?/bin/env([[:space:]]|$)@#!/usr/bin/env\3@' \
        -e '1{/^#!\/usr\/bin\/env/!{s@^#![[:space:]]*(/usr)?(/local)?/bin/([[:alnum:]_.+-]+)[[:space:]]+([^[:space:]].*)$@#!/usr/bin/env -S \3 \4@;s@^#![[:space:]]*(/usr)?(/local)?/bin/([[:alnum:]_.+-]+)[[:space:]]*$@#!/usr/bin/env \3@}}' \
        -e 's@/usr/bin/env@__NIX_ENV__@g' \
        -e "s@${pre}${libdir}(hyprpolkitagent|polkit-kde-authentication-agent-1|polkit-gnome-authentication-agent-1)@\1systemctl --user start hyprpolkitagent@g" \
        -e "s@${pre}${libdir}xdg-desktop-portal(-hyprland|-gtk|-kde)?@\1true@g" \
        -e "s@${pre}${libdir}([^/[:space:]\"';&|()]+\.so(\.[0-9]+)*)@\1${sw}/lib/\4@g" \
        -e "s@${pre}${libdir}([[:alnum:]_.+-]+)@\1\4@g" \
        -e "s@${pre}/usr(/local)?/s?bin/([[:alnum:]_.+-]+)@\1\3@g" \
        -e "s@${pre}/bin/(bash|zsh|fish)@\1\2@g" \
        -e "s@file:///usr(/local)?/share/@file://${sw}/share/@g" \
        -e "s@${pre}/usr(/local)?/share/@\1${sw}/share/@g" \
        -e 's@__NIX_ENV__@/usr/bin/env@g' \
        "$file"
}

for dir in .config .local; do
    [[ -d "$SCRIPT_DIR/$dir" ]] || continue
    while IFS= read -r -d '' src; do
        fix_nixos_paths "$HOME/${src#"$SCRIPT_DIR/"}"
    done < <(find "$SCRIPT_DIR/$dir" -type f -print0)
done
fix_nixos_paths "$HOME/.config/hypr/hyprland.lua"

show_progress 2 $TOTAL_STEPS "$MSG_OPTIMIZE"

command -v fc-cache >/dev/null 2>&1 && fc-cache -f >/dev/null 2>&1 || true

show_progress 3 $TOTAL_STEPS "$MSG_OPTIMIZE"

# ==========================================
# 4. USTAWIENIE TAPETY PULPITOWEJ I IKON
# ==========================================
WALL_BIN=""
if command -v awww >/dev/null 2>&1; then
    WALL_BIN="awww"
fi

if [[ -n "$WALL_BIN" ]]; then
    if ! pgrep -x "${WALL_BIN}-daemon" >/dev/null 2>&1; then
        nohup "${WALL_BIN}-daemon" >/dev/null 2>&1 &
        for _ in $(seq 1 25); do
            "$WALL_BIN" query >/dev/null 2>&1 && break
            sleep 0.2
        done
    fi
    if [[ -f "$wallpaper_PATH" ]]; then
        "$WALL_BIN" img "$wallpaper_PATH" || true
    fi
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
dconf write /org/gnome/desktop/interface/icon-theme "'Spox'" 2>/dev/null || true

show_progress 4 $TOTAL_STEPS "$MSG_OPTIMIZE"

# ==========================================
# 5. KONFIGURACJA EKRANU LOGOWANIA (SDDM)
# ==========================================
SESSION_DIR="$(sed -n 's/^SessionDir=//p' /etc/sddm.conf 2>/dev/null | grep -m1 'wayland-sessions' || true)"
HYPR_SESSION_FILE="${SESSION_DIR%%,*}/hyprland.desktop"
if [[ -f "$HYPR_SESSION_FILE" ]]; then
    sudo mkdir -p /var/lib/sddm
    printf '[Last]\nSession=%s\nUser=%s\n' "$HYPR_SESSION_FILE" "$CURRENT_USER" | sudo tee /var/lib/sddm/state.conf >/dev/null
    id -u sddm &>/dev/null && sudo chown -R sddm:sddm /var/lib/sddm 2>/dev/null || true
fi

show_progress 5 $TOTAL_STEPS "$MSG_OPTIMIZE"

# ==========================================================
# 6. ZAKOŃCZENIE I SPRZĄTANIE
# ==========================================================

show_progress 6 $TOTAL_STEPS "$MSG_FINALIZE"
printf '\n\n' >&3

if [[ "$SCRIPT_LANG" == "pl" ]]; then
    echo -e "${SUCCESS}[OK] KONFIGURACJA ZAKOŃCZONA SUKCESEM!${NC}" >&3
else
    echo -e "${SUCCESS}[OK] CONFIGURATION COMPLETED SUCCESSFULLY!${NC}" >&3
fi

DO_REBOOT=1
exit 0
