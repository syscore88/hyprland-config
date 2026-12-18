#!/usr/bin/env python3
import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
from gi.repository import Gtk, Gdk, GLib
import subprocess
import os
import signal
import time

class TopBar(Gtk.Window):
    def __init__(self):
        Gtk.Window.__init__(self)
        self.set_decorated(False)
        self.set_keep_above(True)
        self.set_type_hint(Gdk.WindowTypeHint.DOCK)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        
        screen = Gdk.Screen.get_default()
        monitor = screen.get_primary_monitor()
        geom = screen.get_monitor_geometry(monitor)
        
        self.set_size_request(geom.width - 8, 30)
        self.move(4, 4)
        
        self.set_visual(screen.get_rgba_visual())
        
        provider = Gtk.CssProvider()
        css = b"""
        window {
            background-color: rgba(20, 20, 25, 0.5);
            border-top: 1px solid #45475a;
            border-radius: 0;
            border: none;
        }
        box {
            background-color: transparent;
        }
        label {
            color: #cdd6f4;
            font-family: "JetBrainsMono Nerd Font";
            font-size: 12px;
            padding: 0 8px;
            margin: 1px 1px;
            border-radius: 4px;
            background-color: rgba(47, 50, 77, 0.7);
        }
        .workspaces label {
            background-color: rgba(47, 50, 77, 0.7);
        }
        .active {
            background-color: #89b4fa !important;
            color: #1e1e2e !important;
            font-weight: bold;
        }
        .weather { color: #89b4fa; font-weight: bold; }
        .network { color: #89b4fa; }
        .audio { color: #a6e3a1; }
        .brightness { color: #f9e2af; font-weight: bold; }
        .battery { color: #f38ba8; }
        .netspeed { color: #a6e3a1; font-weight: bold; }
        .clock { color: #cdd6f4; font-weight: bold; }
        """
        provider.load_from_data(css)
        Gtk.StyleContext.add_provider_for_screen(
            screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )
        
        self.box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=2)
        self.box.set_homogeneous(False)
        self.add(self.box)
        
        # Lewa strona: workspaces 1-5
        self.ws_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=2)
        self.ws_labels = []
        for i in range(1, 6):
            lbl = Gtk.Label(label=str(i))
            lbl.get_style_context().add_class("workspaces")
            if i == 1:
                lbl.get_style_context().add_class("active")
            self.ws_labels.append(lbl)
            self.ws_box.pack_start(lbl, False, False, 0)
        self.box.pack_start(self.ws_box, False, False, 0)
        
        separator1 = Gtk.Label(label="  ")
        self.box.pack_start(separator1, False, False, 0)
        
        # Środek: zegar
        self.clock_lbl = Gtk.Label()
        self.clock_lbl.get_style_context().add_class("clock")
        self.box.pack_start(self.clock_lbl, False, False, 0)
        
        separator2 = Gtk.Label(label="  ")
        self.box.pack_start(separator2, False, False, 0)
        
        # Prawa strona: widżety
        self.weather_lbl = Gtk.Label(label="摒 ładowanie...")
        self.weather_lbl.get_style_context().add_class("weather")
        self.box.pack_start(self.weather_lbl, False, False, 0)
        
        self.net_lbl = Gtk.Label(label=" ładowanie...")
        self.net_lbl.get_style_context().add_class("network")
        self.box.pack_start(self.net_lbl, False, False, 0)
        
        self.audio_lbl = Gtk.Label(label=" ładowanie...")
        self.audio_lbl.get_style_context().add_class("audio")
        self.box.pack_start(self.audio_lbl, False, False, 0)
        
        self.brightness_lbl = Gtk.Label(label=" ładowanie...")
        self.brightness_lbl.get_style_context().add_class("brightness")
        self.box.pack_start(self.brightness_lbl, False, False, 0)
        
        self.bat_lbl = Gtk.Label(label=" ładowanie...")
        self.bat_lbl.get_style_context().add_class("battery")
        self.box.pack_start(self.bat_lbl, False, False, 0)
        
        self.netspeed_lbl = Gtk.Label(label="↓0B/s ↑0B/s")
        self.netspeed_lbl.get_style_context().add_class("netspeed")
        self.box.pack_start(self.netspeed_lbl, False, False, 0)
        
        self.show_all()
        
        # Timery
        GLib.timeout_add_seconds(1, self.update_clock)
        GLib.timeout_add_seconds(5, self.update_weather)
        GLib.timeout_add_seconds(10, self.update_network)
        GLib.timeout_add_seconds(5, self.update_audio)
        GLib.timeout_add_seconds(10, self.update_brightness)
        GLib.timeout_add_seconds(30, self.update_battery)
        GLib.timeout_add_seconds(1, self.update_netspeed)
        
        # Net speed tracking
        self.last_rx = 0
        self.last_tx = 0
        self.last_time = 0
        self.interface = self.detect_interface()
        
        return True
    
    def detect_interface(self):
        try:
            result = subprocess.run(["ip", "route", "get", "1.1.1.1"],
                                   capture_output=True, text=True)
            for part in result.stdout.split():
                if part == "dev":
                    continue
            # Parse output
            parts = result.stdout.split()
            for i, p in enumerate(parts):
                if p == "dev" and i + 1 < len(parts):
                    return parts[i + 1]
        except:
            pass
        return "wlan0"
    
    def run_cmd(self, cmd):
        try:
            result = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=5)
            return result.stdout.strip()
        except:
            return ""
    
    def update_clock(self):
        days = ["niedziela", "poniedziałek", "wtorek", "środa", "czwartek", "piątek", "sobota"]
        months = ["styczeń", "luty", "marzec", "kwiecień", "maj", "czerwiec",
                  "lipiec", "sierpień", "wrzesień", "październik", "listopad", "grudzień"]
        now = time.localtime()
        dow = days[now.tm_wday]
        day = now.tm_mday
        month = months[now.tm_mon - 1]
        year = now.tm_year
        t = time.strftime("%H:%M")
        self.clock_lbl.set_text(f"{dow}, {day} {month} {year} {t}")
        return True
    
    def update_weather(self):
        data = self.run_cmd("curl -s --max-time 5 'https://wttr.in/?format=%c+%t' 2>/dev/null")
        if data:
            self.weather_lbl.set_text(f"摒 {data}")
        else:
            self.weather_lbl.set_text("摒 N/D")
        return True
    
    def update_network(self):
        essid = self.run_cmd("iwgetid -r 2>/dev/null")
        if essid:
            self.net_lbl.set_text(f" {essid}")
        else:
            self.net_lbl.set_text("睊 disconnected")
        return True
    
    def update_audio(self):
        vol = self.run_cmd("pamixer --get-volume 2>/dev/null")
        mute = self.run_cmd("pamixer --get-mute 2>/dev/null")
        if mute == "true":
            self.audio_lbl.set_text(" muted")
        elif vol:
            self.audio_lbl.set_text(f" {vol}%")
        else:
            self.audio_lbl.set_text(" N/D")
        return True
    
    def update_brightness(self):
        brightness = self.run_cmd("brightnessctl g 2>/dev/null")
        max_brightness = self.run_cmd("brightnessctl m 2>/dev/null")
        if brightness and max_brightness:
            try:
                pct = int(int(brightness) / int(max_brightness) * 100)
                self.brightness_lbl.set_text(f" {pct}%")
            except:
                self.brightness_lbl.set_text(" N/D")
        else:
            self.brightness_lbl.set_text(" N/D")
        return True
    
    def update_battery(self):
        try:
            with open("/sys/class/power_supply/BAT0/capacity", "r") as f:
                cap = f.read().strip()
            with open("/sys/class/power_supply/BAT0/status", "r") as f:
                status = f.read().strip()
            icon = "" if int(cap) > 80 else "" if int(cap) > 60 else "" if int(cap) > 40 else "" if int(cap) > 20 else ""
            if status == "Charging":
                icon = ""
            self.bat_lbl.set_text(f"{icon} {cap}%")
        except:
            self.bat_lbl.set_text(" N/D")
        return True
    
    def update_netspeed(self):
        iface = self.interface
        try:
            with open(f"/sys/class/net/{iface}/statistics/rx_bytes") as f:
                curr_rx = int(f.read().strip())
            with open(f"/sys/class/net/{iface}/statistics/tx_bytes") as f:
                curr_tx = int(f.read().strip())
        except:
            return True
        
        curr_time = time.time() * 1_000_000_000
        
        if self.last_time == 0:
            self.last_rx = curr_rx
            self.last_tx = curr_tx
            self.last_time = curr_time
            self.netspeed_lbl.set_text("↓0B/s ↑0B/s")
            return True
        
        time_diff = max((curr_time - self.last_time) / 1_000_000, 100)  # ms
        rx_diff = max(curr_rx - self.last_rx, 0)
        tx_diff = max(curr_tx - self.last_tx, 0)
        rx_speed = rx_diff * 1000 / time_diff  # B/s
        tx_speed = tx_diff * 1000 / time_diff
        
        def fmt(s):
            if s > 1048576: return f"{int(s/1048576)}MB/s"
            elif s > 1024: return f"{int(s/1024)}KB/s"
            else: return f"{int(s)}B/s"
        
        self.netspeed_lbl.set_text(f"↓{fmt(rx_speed)} ↑{fmt(tx_speed)}")
        self.last_rx = curr_rx
        self.last_tx = curr_tx
        self.last_time = curr_time
        return True

def main():
    signal.signal(signal.SIGINT, signal.SIG_DFL)
    win = TopBar()
    win.connect("destroy", Gtk.main_quit)
    Gtk.main()

if __name__ == "__main__":
    main()
