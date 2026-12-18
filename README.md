# 🖥️ Hyprland Configuration Script

An automated Bash shell script for complete installation and configuration of the **Hyprland** Wayland desktop across popular Linux distributions. The script automatically detects the system package manager, installs Hyprland together with its core utilities (Waybar, Wofi, Mako, Hyprpaper, Hyprlock and more), temporarily grants passwordless sudo for a smooth unattended run, copies user configurations, sets the desktop and login wallpapers, installs a custom SDDM login theme, and finishes with a full system reboot.

The script auto-detects the system language (Polish/English) from the `LANG`/`LC_ALL` locale and prints all status messages accordingly. The same applies to the Waybar widget scripts and menus shipped with the configuration.

---

## 🚀 Script Features

- **Automatic Linux Distribution Detection**: Support for Arch Linux (and derivatives), Debian/Ubuntu, Fedora/RHEL, openSUSE/SUSE, Void Linux and NixOS.
- **Temporary Passwordless Sudo**: Requests the admin password once at the start, then configures a temporary `NOPASSWD` rule (via `/etc/sudoers.d/` after `visudo` validation, or a `polkit`/`run0` rule on systems without `visudo`) so the rest of the script can run unattended. The rule is automatically removed at the end of the script.
- **Hyprland Package Installation**: Installs Hyprland, Waybar, Wofi, Mako, Kitty, Dolphin, Hyprpaper, Hyprlock, Hypridle, SwayOSD, Bluetooth tools, clipboard manager, fonts, SDDM and more, resolving distribution-specific package names automatically. Packages that fail to install are collected and reported at the end.
- **Package Manager Safety**: Temporarily masks PackageKit during the run (and restores it afterwards) and waits up to 5 minutes for any running package manager lock to be released.
- **Configuration Files Sync**:
  - Copies `.config/` folder contents to `~/.config/`
  - Copies `.local/` folder contents to `~/.local/`
  - Generates `~/.config/hypr/hyprpaper.conf` pointing at the installed wallpaper
- **Wallpaper Management**:
  - Desktop wallpaper copied from `wallpaper.jpg` to your Pictures directory (resolved with `xdg-user-dir`, falling back to `~/Pictures`) and applied through Hyprpaper.
  - Login screen wallpaper copied from `login-wallpaper.png` to `/usr/share/backgrounds/`.
- **Custom SDDM Login Theme**: Generates and installs a Qt6 SDDM theme named `hypr` with a clock, date, user and session selectors, and reboot/shutdown buttons. Theme labels are translated automatically. The Hyprland session is set as the default for the current user.
- **Icon Theme**: Sets the `Spox` icon theme for GTK 3, GTK 4 and GSettings (the theme itself must be provided in `.local/share/icons`).
- **Progress Bar & Logging**: Displays a live progress bar across the installation steps. On failure, a detailed log is saved to `~/install_error_<timestamp>.log`.

---

## 🐧 Supported Distributions

The script identifies the OS using `/etc/os-release` (falling back to `ID_LIKE`) and selects the corresponding package manager:

| Distribution | Package Manager |
| :--- | :--- |
| **Arch Linux / Manjaro / EndeavourOS** | `pacman` |
| **Debian / Ubuntu** | `apt` |
| **openSUSE / SUSE** | `zypper` |
| **Fedora / RHEL** | `dnf` |
| **Void** | `xbps` |
| **NixOS** | `nix` (via the separate `nix.sh` script) |

On an unrecognized distribution the package installation is skipped with a warning, while the configuration files are still copied.

---

## 🔍 Module Details

### 1. Permissions & Distribution Detection
Verifies the script is **not** run as root, requests the sudo password once, and grants a temporary `NOPASSWD` rule (kept alive with a background refresher) for the duration of the run. The OS is detected via `/etc/os-release`.

### 2. Package Installation
Updates the system, then iterates over the package list for the detected distribution, skipping packages that are already installed. Any package that fails is added to a list shown in the final summary and recorded in the log.

### 3. Configuration Copy
If `/usr/share/hypr/hyprland.lua` exists, it is used as a base for `~/.config/hypr/hyprland.lua`. Afterwards the `.config` and `.local` folders from the script directory are copied into the home directory, overwriting the defaults, and the wallpaper is installed.

### 4. Desktop Wallpaper & Icons
Creates `~/.config/hypr/hyprpaper.conf` with the installed wallpaper (`fit_mode = cover`) and sets the `Spox` icon theme in the GTK settings files and GSettings.

### 5. Login Screen (SDDM)
- `login-wallpaper.png` is installed to `/usr/share/backgrounds/login-wallpaper.png`.
- The `hypr` theme (`metadata.desktop`, `theme.conf`, `Main.qml`) is written to `/usr/share/sddm/themes/hypr`.
- `/etc/sddm.conf.d/10-hypr.conf` selects the theme, enables NumLock, picks an available cursor theme (Breeze or Adwaita) and remembers the last user and session.
- SDDM is enabled and the system boots to the graphical target (on Void, the required runit services are linked instead).

### 6. Finalization
The temporary sudo/polkit rule is removed and the system automatically **reboots** (`systemctl reboot`) to apply all changes.

---

## 📁 Repository Layout

The script expects the following files next to `install.sh`:

```
hyprland-config/
├── install.sh
├── nix.sh                 # installer for NixOS
├── wallpaper.jpg          # desktop wallpaper (optional, skipped with a warning if missing)
├── login-wallpaper.png    # SDDM login wallpaper (optional, skipped with a warning if missing)
├── .config/               # copied to ~/.config (hypr, waybar, wofi, ...)
└── .local/                # copied to ~/.local
```

---

## 🚀 How to Run

**1. Clone the repository or download the files**
```bash
git clone https://github.com/syscore88/hyprland-config.git
```

**2. Enter the downloaded folder**
```bash
cd hyprland-config
```

**3. Make the script executable**
```bash
chmod +x install.sh
```

**3.1. For NixOS**
```bash
chmod +x nix.sh
```

**4. Run the script**
> ⚠️ **IMPORTANT:** Run the script as a **regular user** (NOT as root/sudo). The script will ask for the administrator password at the start to configure temporary elevated privileges.
```bash
./install.sh
```

**4.1. For NixOS**
```bash
./nix.sh
```
<img width="1280" height="800" alt="Screenshot_archlinux_2026-12-19_00:01:40" src="https://github.com/user-attachments/assets/f716fee3-8e7e-4bc4-8e1d-45fb709ecbb3" />

---

### ☕ Support the Project

If you find this tool helpful and it saved you some time, consider buying me a coffee to support further development! 

[![Buy Me A Coffee](https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png)](https://buymeacoffee.com/bartekszczecinski)

---

If you find this project useful, leave a star! ⭐

---

## ⚠️ Important Notes

* **Auto-Reboot:** After the configuration completes, the script **restarts the computer immediately** so that all changes to the display manager and desktop environment are properly loaded. Save your work before running!
* **Temporary privileges:** The script creates a `/etc/sudoers.d/99-temp-installer` file (or a polkit rule on `run0` systems) to avoid password prompts during execution. This file is **completely removed** just before the script finishes.
* **Existing configuration:** Files from `.config` and `.local` overwrite files with the same names in your home directory. Back up your current configuration first.
* **Logs:** If something goes wrong, check `~/install_error_<timestamp>.log`.
