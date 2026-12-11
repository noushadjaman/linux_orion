#!/usr/bin/env python3
"""
orion-app.py - Unified Linux Orion Desktop Starting Window & Engineering Utilities

Installed at /usr/local/bin/orion with symlinks for:
  orion-welcome, emu8086, keil-uvision5, logisim-evolution,
  orion-pinout, orion-flightmode-toggle, orion-focus-toggle
"""

import getpass
import json
import os
import platform
import shutil
import subprocess
import sys

STARTPAGE_URL = "file:///usr/share/linux-orion/startpage/index.html"
NETLOCK_BIN = "/usr/local/sbin/orion-netlock"
LOGO_CANDIDATES = (
    "/usr/share/icons/hicolor/256x256/apps/linux-orion.png",
    "/usr/share/pixmaps/linux-orion.png",
    "/usr/share/icons/hicolor/scalable/apps/linux-orion.svg",
)

PINOUTS = {
    "stm32": """===================================================================
       STM32F103C8T6 "Blue Pill" Pinout Reference (ARM Cortex-M3)
===================================================================
                      +-------------------+
                      | [USB MICRO-B]     |
            VBAT  [ ] | B12           GND | [ ] GND
             PC13 [ ] | B13           GND | [ ] GND
             PC14 [ ] | B14          3.3V | [ ] 3.3V
             PC15 [ ] | B15         RESET | [ ] NRST
              PA0 [ ] | A8            B11 | [ ] PB11 (I2C2 SDA)
      (ADC0)  PA1 [ ] | A9            B10 | [ ] PB10 (I2C2 SCL)
      (ADC1)  PA2 [ ] | A10            B1 | [ ] PB1  (ADC9)
      (ADC2)  PA3 [ ] | A11            B0 | [ ] PB0  (ADC8)
      (ADC3)  PA4 [ ] | A12           A7  | [ ] PA7  (SPI1 MOSI)
 (SPI1 NSS)   PA5 [ ] | A15           A6  | [ ] PA6  (SPI1 MISO)
 (SPI1 SCK)   PA6 [ ] | B3            A5  | [ ] PA5  (SPI1 SCK)
              PA7 [ ] | B4            A4  | [ ] PA4  (SPI1 NSS)
              PB0 [ ] | B5            A3  | [ ] PA3  (USART2 RX)
              PB1 [ ] | B6            A2  | [ ] PA2  (USART2 TX)
 (BOOT1)     PB2  [ ] | B7            A1  | [ ] PA1  (ADC1)
 (BOOT0)    BOOT0 [ ] | B8            A0  | [ ] PA0  (WKUP/ADC0)
             PB10 [ ] | B9           C15  | [ ] PC15 (OSC32 OUT)
             PB11 [ ] | 5V           C14  | [ ] PC14 (OSC32 IN)
              GND [ ] | GND          C13  | [ ] PC13 (Onboard LED)
             3.3V [ ] | 3.3V         VBAT | [ ] VBAT
                      +-------------------+
  SWD Header: [3.3V] [SWDIO/PA13] [SWCLK/PA14] [GND]
===================================================================""",
    "arduino": """===================================================================
              Arduino Uno R3 (ATmega328P) Pinout
===================================================================
                        +---------------+
                        |      USB      |
                        +---------------+
                   NC - [ ]           [ ] - SCL (A5)
                IOREF - [ ]           [ ] - SDA (A4)
                RESET - [ ]           [ ] - AREF
                 3.3V - [ ]           [ ] - GND
                   5V - [ ]           [ ] - 13 (SCK)
                  GND - [ ]           [ ] - 12 (MISO)
                  GND - [ ]           [ ] - ~11 (PWM/MOSI)
                  VIN - [ ]           [ ] - ~10 (PWM/SS)
                        |             [ ] - ~9  (PWM)
             (ADC0) A0 - [ ]           [ ] - 8
             (ADC1) A1 - [ ]           [ ] - 7
             (ADC2) A2 - [ ]           [ ] - ~6  (PWM)
             (ADC3) A3 - [ ]           [ ] - ~5  (PWM)
       (I2C SDA) A4 - [ ]             [ ] - 4
       (I2C SCL) A5 - [ ]             [ ] - ~3  (PWM/INT1)
                        |             [ ] - 2   (INT0)
                        |             [ ] - 1   (TX)
                        |             [ ] - 0   (RX)
                        +---------------+
===================================================================""",
    "esp32": """===================================================================
                ESP32 NodeMCU 38-Pin Pinout
===================================================================
                       +---------------+
                       |   ESP-WROOM   |
                       |      32       |
                       +---------------+
                 3.3V -|1            38|- GND
                   EN -|2            37|- GPIO23 (VSPI MOSI)
          (ADC) GPIO36 -|3            36|- GPIO22 (I2C SCL)
          (ADC) GPIO39 -|4            35|- GPIO1  (TX0)
          (ADC) GPIO34 -|5            34|- GPIO3  (RX0)
          (ADC) GPIO35 -|6            33|- GPIO21 (I2C SDA)
         (TOUCH) GPIO32 -|7           32|- GND
         (TOUCH) GPIO33 -|8           31|- GPIO19 (VSPI MISO)
         (DAC1)  GPIO25 -|9           30|- GPIO18 (VSPI SCK)
         (DAC2)  GPIO26 -|10          29|- GPIO5  (VSPI SS)
                 GPIO27 -|11          28|- GPIO17 (UART2 TX)
                 GPIO14 -|12          27|- GPIO16 (UART2 RX)
                 GPIO12 -|13          26|- GPIO4  (TOUCH)
                  GND -|14            25|- GPIO0  (BOOT)
                 GPIO13 -|15          24|- GPIO2  (LED)
                       +---------------+
===================================================================""",
    "pico": """===================================================================
                Raspberry Pi Pico (RP2040) Pinout
===================================================================
                       +---------------+
                       |  [USB Micro]  |
             GP0 (TX0) - [ ] 1     40 [ ] - VBUS (5V in)
             GP1 (RX0) - [ ] 2     39 [ ] - VSYS
                   GND - [ ] 3     38 [ ] - 3V3_EN
             GP2 (SDA) - [ ] 4     37 [ ] - 3V3_OUT
             GP3 (SCL) - [ ] 5     36 [ ] - 3V3_ADC_VREF
===================================================================""",
}

PINOUT_ALIASES = {
    "stm32": "stm32", "bluepill": "stm32", "stm32f103": "stm32",
    "arduino": "arduino", "uno": "arduino", "atmega328": "arduino",
    "esp32": "esp32", "nodemcu-32s": "esp32",
    "pico": "pico", "rp2040": "pico",
}


def has_gui():
    return bool(os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY"))


def notify(icon, title, body):
    if has_gui() and shutil.which("notify-send"):
        subprocess.run(["notify-send", "-i", icon, "-t", "3500", title, body], check=False)


def zenity_dialog(kind, title, text, width=420):
    if has_gui() and shutil.which("zenity"):
        subprocess.run(
            ["zenity", f"--{kind}", f"--title={title}", f"--text={text}", f"--width={width}"],
            stderr=subprocess.DEVNULL,
            check=False,
        )


def launch_detached(cmd):
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


# ==============================================================================
# Engineering Tool Wrappers & Utilities
# ==============================================================================
def cmd_emu8086(args):
    home = os.path.expanduser("~")
    prefixes = [
        (os.path.join(home, ".wine-emu8086"), os.path.join(home, ".wine-emu8086/drive_c/emu8086/emu8086.exe")),
        (None, os.path.join(home, ".wine/drive_c/emu8086/emu8086.exe")),
        (None, os.path.join(home, ".wine/drive_c/Program Files (x86)/emu8086/emu8086.exe")),
    ]
    for prefix, exe in prefixes:
        if os.path.isfile(exe):
            env = os.environ.copy()
            if prefix:
                env["WINEPREFIX"] = prefix
            os.execvpe("wine", ["wine", exe, *args], env)

    zenity_dialog(
        "info",
        "Linux Orion - EMU8086 Setup",
        "EMU8086 is a Windows 8086 emulator.\n\n"
        "Wine and DOSBox are pre-installed in Linux Orion.\n"
        "Place emu8086.exe in ~/.wine-emu8086/drive_c/emu8086/ or open it with Wine.\n\n"
        "Starting DOSBox 8086 Assembly Environment now...",
        460,
    )
    for dos in ("dosbox", "dosbox-x"):
        if shutil.which(dos):
            os.execvp(dos, [dos])
    print("Please install emu8086.exe under Wine or launch dosbox.")
    return 1


def cmd_keil(args):
    home = os.path.expanduser("~")
    prefix = os.environ.get("KEIL_WINEPREFIX", os.path.join(home, ".wine-keil"))
    candidates = [
        os.path.join(prefix, "drive_c/Keil_v5/UV4/UV4.exe"),
        os.path.join(home, ".wine/drive_c/Keil_v5/UV4/UV4.exe"),
        os.path.join(home, ".wine/drive_c/Keil/UV4/UV4.exe"),
        os.path.join(prefix, "drive_c/Program Files/Keil_v5/UV4/UV4.exe"),
        os.path.join(prefix, "drive_c/Program Files (x86)/Keil_v5/UV4/UV4.exe"),
    ]
    env = os.environ.copy()
    env["WINEPREFIX"] = prefix
    for exe in candidates:
        if os.path.isfile(exe):
            os.execvpe("wine", ["wine", exe, *args], env)

    zenity_dialog(
        "info",
        "Linux Orion - Keil uVision 5 Setup",
        "Keil uVision 5 was not found.\n\n"
        "To install Keil under Wine:\n"
        "  WINEPREFIX=~/.wine-keil wine /path/to/mdk5xx.exe\n\n"
        "Or use the native VS Code ARM Cortex-Debug + GCC toolchain!",
        500,
    )
    return 0


def cmd_logisim(args):
    for exe in ("/usr/bin/logisim-evolution", "/opt/logisim-evolution/bin/logisim-evolution"):
        if os.path.isfile(exe) and os.access(exe, os.X_OK):
            os.execvp(exe, [exe, *args])
    jars = (
        "/usr/share/logisim-evolution/logisim-evolution.jar",
        "/opt/logisim-evolution/logisim-evolution.jar",
        os.path.expanduser("~/.local/share/logisim-evolution.jar"),
    )
    for jar in jars:
        if os.path.isfile(jar):
            os.execvp("java", ["java", "-jar", jar, *args])
    zenity_dialog("error", "Logisim Evolution", "Logisim Evolution executable or JAR is missing.", 380)
    return 1


def cmd_pinout(args):
    key = PINOUT_ALIASES.get(args[0].lower(), "") if args else ""
    if key in PINOUTS:
        print(PINOUTS[key])
        return 0
    print("Linux Orion Pinout Reference Utility")
    print("Usage: orion-pinout <board>\n")
    print("Available boards:")
    print("  stm32     - STM32F103 Blue Pill ARM Cortex-M3")
    print("  arduino   - Arduino Uno R3 (ATmega328P)")
    print("  esp32     - ESP32 38-Pin DevKit")
    print("  pico      - Raspberry Pi Pico RP2040")
    return 0


def cmd_focus(_args):
    res = subprocess.run(
        ["gsettings", "get", "org.gnome.desktop.notifications", "show-banners"],
        capture_output=True, text=True, check=False,
    )
    current = res.stdout.strip() or "true"
    new_val = "false" if current == "true" else "true"
    subprocess.run(["gsettings", "set", "org.gnome.desktop.notifications", "show-banners", new_val], check=False)
    msg = "Do Not Disturb Activated (Exam/Study Mode)" if new_val == "false" else "Notifications Restored (Normal Mode)"
    notify("preferences-system-notifications", "Focus Mode", msg)
    print(f"Focus Mode: {'ACTIVATED' if new_val == 'false' else 'DEACTIVATED'}")
    return 0


def prompt_passcode_gui(error_msg=None):
    try:
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import Gtk

        dialog = Gtk.Dialog(title="Linux Orion — Supervisor Unlock", modal=True)
        dialog.set_default_size(410, -1)
        dialog.set_position(Gtk.WindowPosition.CENTER)
        dialog.set_keep_above(True)
        dialog.add_button("Cancel", Gtk.ResponseType.CANCEL)
        ok_btn = dialog.add_button("Unlock", Gtk.ResponseType.OK)
        ok_btn.get_style_context().add_class("suggested-action")
        dialog.set_default_response(Gtk.ResponseType.OK)

        box = dialog.get_content_area()
        box.set_spacing(10)
        box.set_margin_top(16)
        box.set_margin_bottom(12)
        box.set_margin_start(18)
        box.set_margin_end(18)

        lbl = Gtk.Label(label="Lab Flight Mode is LOCKED.\nEnter the supervisor passcode to restore internet:")
        lbl.set_xalign(0)
        lbl.set_line_wrap(True)
        box.pack_start(lbl, False, False, 0)

        entry = Gtk.Entry()
        entry.set_visibility(False)
        entry.set_activates_default(True)
        entry.set_placeholder_text("Supervisor passcode")
        box.pack_start(entry, False, False, 0)

        show_chk = Gtk.CheckButton(label="Show passcode")
        show_chk.connect("toggled", lambda w: entry.set_visibility(w.get_active()))
        box.pack_start(show_chk, False, False, 0)

        if error_msg:
            err_lbl = Gtk.Label()
            err_lbl.set_markup(f'<span foreground="#f87171"><b>{error_msg}</b></span>')
            err_lbl.set_xalign(0)
            box.pack_start(err_lbl, False, False, 0)

        dialog.show_all()
        entry.grab_focus()
        resp = dialog.run()
        val = entry.get_text() if resp == Gtk.ResponseType.OK else None
        dialog.destroy()
        while Gtk.events_pending():
            Gtk.main_iteration()
        return val
    except Exception:
        if shutil.which("zenity"):
            res = subprocess.run(
                ["zenity", "--password", "--title=Linux Orion — Supervisor Unlock"],
                capture_output=True, text=True, check=False,
            )
            return res.stdout.rstrip("\r\n") if res.returncode == 0 else None
        return None


def show_gui_message(kind, title, text):
    try:
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import Gtk

        msg_type = Gtk.MessageType.ERROR if kind == "error" else Gtk.MessageType.INFO
        dlg = Gtk.MessageDialog(
            flags=Gtk.DialogFlags.MODAL,
            message_type=msg_type,
            buttons=Gtk.ButtonsType.OK,
            text=title,
        )
        dlg.format_secondary_text(text)
        dlg.set_position(Gtk.WindowPosition.CENTER)
        dlg.set_keep_above(True)
        dlg.run()
        dlg.destroy()
        while Gtk.events_pending():
            Gtk.main_iteration()
        return
    except Exception:
        zenity_dialog(kind, title, text, 420)


def get_netlock_status():
    if not os.path.isfile(NETLOCK_BIN):
        return "missing", f"Lab netlock controller ({NETLOCK_BIN}) is missing."
    cmd = [NETLOCK_BIN, "status"] if os.geteuid() == 0 else ["sudo", "-n", NETLOCK_BIN, "status"]
    res = subprocess.run(cmd, capture_output=True, text=True, check=False)
    status = res.stdout.strip()
    if status in ("locked", "unlocked"):
        return status, ""
    detail = (res.stderr or res.stdout).strip() or "Check /etc/sudoers.d/orion-netlock."
    return "error", detail


def cmd_flightmode(args):
    quiet = "--quiet" in args
    status, err = get_netlock_status()
    if status in ("missing", "error"):
        show_gui_message("error", "Linux Orion — Lab Flight Mode", f"Unable to access {NETLOCK_BIN}.\n{err}")
        return 1

    def run_netlock(subcmd, stdin_text=None):
        cmd = [NETLOCK_BIN, subcmd] if os.geteuid() == 0 else ["sudo", "-n", NETLOCK_BIN, subcmd]
        return subprocess.run(cmd, input=stdin_text, capture_output=True, text=True, check=False)

    if status == "unlocked":
        res = run_netlock("lock")
        if res.returncode != 0:
            show_gui_message("error", "Linux Orion — Lab Flight Mode", (res.stderr or "Failed to lock Flight Mode.").strip())
            return 1
        notify("network-offline", "Lab Flight Mode LOCKED", "Internet and wireless radios disabled. Supervisor passcode required to unlock.")
        if has_gui() and not quiet:
            show_gui_message(
                "info",
                "Lab Flight Mode LOCKED",
                "Internet, Wi-Fi, and Bluetooth are now disabled.\nClick Lab Flight Mode again and enter the supervisor passcode to unlock.",
            )
        print("Flight Mode: LOCKED (Passcode required to unlock)")
        return 0

    if has_gui():
        err_msg = None
        while True:
            entered = prompt_passcode_gui(err_msg)
            if entered is None:
                return 0
            if not entered:
                err_msg = "Passcode cannot be empty."
                continue
            if run_netlock("unlock", stdin_text=entered + "\n").returncode == 0:
                notify("network-wireless", "Lab Flight Mode OFF", "Supervisor verified — Internet and wireless radios restored.")
                if not quiet:
                    show_gui_message("info", "Lab Flight Mode UNLOCKED", "Supervisor verified. Internet and wireless radios are restored.")
                print("Flight Mode: UNLOCKED (Internet and radios active)")
                return 0
            err_msg = "Incorrect supervisor passcode. Please try again."
    elif sys.stdin.isatty():
        passwd = getpass.getpass("Flight Mode is locked. Enter supervisor passcode to unlock: ")
        if not passwd:
            return 0
        if run_netlock("unlock", stdin_text=passwd + "\n").returncode == 0:
            print("Flight Mode: UNLOCKED (Internet and radios active)")
            return 0
        print("Incorrect supervisor passcode. Flight Mode remains locked.", file=sys.stderr)
        return 1
    else:
        print("No interactive prompt available to enter supervisor passcode.", file=sys.stderr)
        return 1


# ==============================================================================
# GTK3 Starting Window (orion-welcome)
# ==============================================================================
def cmd_welcome(args):
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("GdkPixbuf", "2.0")
    from gi.repository import Gdk, GdkPixbuf, GLib, Gtk

    cfg_dir = os.path.join(GLib.get_user_config_dir(), "linux-orion")
    cfg_path = os.path.join(cfg_dir, "welcome.json")

    def load_cfg():
        try:
            with open(cfg_path, "r", encoding="utf-8") as fh:
                data = json.load(fh)
                if isinstance(data, dict):
                    return data
        except (FileNotFoundError, json.JSONDecodeError, OSError):
            pass
        return {"show_on_startup": True}

    def save_cfg(cfg):
        os.makedirs(cfg_dir, exist_ok=True)
        with open(cfg_path, "w", encoding="utf-8") as fh:
            json.dump(cfg, fh, indent=2)

    def ensure_gnome_shortcuts():
        if not shutil.which("gsettings"):
            return
        base = "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings"
        flight_schema = f"org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:{base}/custom1/"
        probe = subprocess.run(
            ["gsettings", "get", flight_schema, "binding"],
            capture_output=True,
            text=True,
        )
        if probe.returncode != 0 or probe.stdout.strip() not in ("", "''", "@as []"):
            return
        shortcuts = [
            ("custom0", "VS Code", "code", "<Control><Alt>v"),
            ("custom1", "Lab Flight Mode Lock", "/usr/local/bin/orion-flightmode-toggle", "<Control><Alt>f"),
            ("custom2", "Orion Terminal", "gnome-terminal", "<Control><Alt>t"),
            ("custom3", "Engineering Calculator", "qalculate-gtk", "<Control><Alt>c"),
            ("custom4", "Exam Focus / Do Not Disturb", "/usr/local/bin/orion-focus-toggle", "<Control><Alt>d"),
            ("custom5", "Logisim Evolution", "/usr/local/bin/logisim-evolution", "<Control><Alt>l"),
            ("custom6", "KiCad PCB Design", "kicad", "<Control><Alt>k"),
        ]
        paths = [f"{base}/{slot}/" for slot, _, _, _ in shortcuts]
        subprocess.run(
            ["gsettings", "set", "org.gnome.settings-daemon.plugins.media-keys", "custom-keybindings", str(paths)],
            check=False,
        )
        for slot, name, command, binding in shortcuts:
            schema = f"org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:{base}/{slot}/"
            subprocess.run(["gsettings", "set", schema, "name", name], check=False)
            subprocess.run(["gsettings", "set", schema, "command", command], check=False)
            subprocess.run(["gsettings", "set", schema, "binding", binding], check=False)

    ensure_gnome_shortcuts()

    if "--autostart" in args and not load_cfg().get("show_on_startup", True):
        return 0

    def read_os_info():
        pretty = "Linux Orion 1.0 (RUET CSE Engineering Edition)"
        try:
            with open("/etc/os-release", "r", encoding="utf-8") as fh:
                for line in fh:
                    if line.startswith("PRETTY_NAME="):
                        pretty = line.split("=", 1)[1].strip().strip('"')
                        break
        except OSError:
            pass
        ram_gb = ""
        try:
            with open("/proc/meminfo", "r", encoding="utf-8") as fh:
                for line in fh:
                    if line.startswith("MemTotal:"):
                        ram_gb = f"{int(line.split()[1]) / (1024 * 1024):.1f} GB RAM"
                        break
        except (OSError, ValueError):
            pass
        parts = [pretty, f"Kernel {platform.release().split('-')[0]}"]
        if ram_gb:
            parts.append(ram_gb)
        return "  •  ".join(parts)

    def open_terminal(cmd_str):
        term = shutil.which("gnome-terminal") or shutil.which("x-terminal-emulator")
        if term and os.path.basename(term) == "gnome-terminal":
            launch_detached([term, "--", "bash", "-lc", f"{cmd_str}; echo; read -rp 'Press Enter to close...'"])
        elif term:
            launch_detached([term, "-e", "bash", "-lc", f"{cmd_str}; echo; read -rp 'Press Enter to close...'"])

    logo_path = next((p for p in LOGO_CANDIDATES if os.path.isfile(p)), None)

    class WelcomeWindow(Gtk.ApplicationWindow):
        def __init__(self, app):
            super().__init__(application=app, title="Linux Orion — Starting Page")
            self.set_wmclass("orion-welcome", "orion-welcome")
            self.set_default_size(940, 650)
            self.set_position(Gtk.WindowPosition.CENTER)
            if logo_path:
                try:
                    self.set_icon_from_file(logo_path)
                except GLib.Error:
                    self.set_icon_name("linux-orion")
            else:
                self.set_icon_name("linux-orion")

            css = b"""
            .orion-root { background-color: #050a18; color: #f1f5f9; }
            .orion-hero {
                background: linear-gradient(135deg, #0b1630 0%, #091124 60%, #111c3a 100%);
                border: 1px solid rgba(56, 189, 248, 0.35);
                border-radius: 18px;
                padding: 22px 26px;
            }
            .orion-logo-ring {
                background: radial-gradient(circle, rgba(56,189,248,0.22) 0%, rgba(56,189,248,0.0) 72%);
                border-radius: 9999px;
                padding: 6px;
            }
            .orion-badge {
                background-color: rgba(56, 189, 248, 0.14);
                color: #38bdf8;
                border: 1px solid rgba(56, 189, 248, 0.35);
                border-radius: 999px;
                padding: 4px 12px;
                font-size: 11px;
                font-weight: 700;
            }
            .orion-title { color: #f8fafc; font-size: 28px; font-weight: 800; letter-spacing: 1px; }
            .orion-subtitle { color: #94a3b8; font-size: 13px; }
            .orion-sysinfo { color: #7dd3fc; font-size: 12px; font-weight: 600; }
            .orion-section-title { color: #cbd5e1; font-size: 14px; font-weight: 700; letter-spacing: 0.5px; }
            .orion-card-btn {
                background: #0b1328;
                border: 1px solid rgba(148, 163, 184, 0.22);
                border-radius: 12px;
                padding: 12px 14px;
                color: #e2e8f0;
            }
            .orion-card-btn:hover { background: #112042; border-color: #38bdf8; }
            .orion-card-title { color: #f8fafc; font-size: 14px; font-weight: 700; }
            .orion-card-desc { color: #94a3b8; font-size: 11.5px; }
            .orion-card-key { color: #38bdf8; font-family: monospace; font-size: 11px; font-weight: 700; }
            .orion-cli-box { background: #080f21; border: 1px solid rgba(56, 189, 248, 0.2); border-radius: 12px; padding: 12px 16px; }
            .orion-cli-text { color: #34d399; font-family: monospace; font-size: 12px; }
            .orion-footer { background: #030712; border-top: 1px solid rgba(148, 163, 184, 0.18); padding: 12px 24px; }
            .orion-primary-btn { background: linear-gradient(135deg, #0284c7, #4f46e5); color: #ffffff; border: none; border-radius: 8px; padding: 8px 18px; font-weight: 700; }
            .orion-secondary-btn { background: rgba(56, 189, 248, 0.12); color: #38bdf8; border: 1px solid rgba(56, 189, 248, 0.35); border-radius: 8px; padding: 10px 14px; font-weight: 600; }
            .orion-secondary-btn:hover { background: rgba(56, 189, 248, 0.22); border-color: #38bdf8; }
            .orion-locked-btn { background: rgba(239, 68, 68, 0.18); color: #fca5a5; border: 1px solid rgba(239, 68, 68, 0.55); border-radius: 8px; padding: 10px 14px; font-weight: 700; }
            .orion-locked-btn:hover { background: rgba(239, 68, 68, 0.28); border-color: #f87171; }
            """
            provider = Gtk.CssProvider()
            provider.load_from_data(css)
            Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

            root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
            root.get_style_context().add_class("orion-root")
            self.add(root)

            scroll = Gtk.ScrolledWindow()
            scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
            root.pack_start(scroll, True, True, 0)

            content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=20)
            content.set_margin_top(28)
            content.set_margin_bottom(24)
            content.set_margin_start(32)
            content.set_margin_end(32)
            scroll.add(content)

            content.pack_start(self._hero(), False, False, 0)
            content.pack_start(self._label("Engineering Suite & Applications", "orion-section-title"), False, False, 0)
            content.pack_start(self._app_grid(), False, False, 0)
            content.pack_start(self._label("Quick Lab Controls & Terminal Helpers", "orion-section-title"), False, False, 0)
            content.pack_start(self._tools_row(), False, False, 0)
            root.pack_start(self._footer(), False, False, 0)

        @staticmethod
        def _label(text, css_class):
            lbl = Gtk.Label(label=text)
            lbl.set_xalign(0)
            lbl.get_style_context().add_class(css_class)
            return lbl

        def _hero(self):
            hero = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=22)
            hero.get_style_context().add_class("orion-hero")

            logo_wrap = Gtk.Box()
            logo_wrap.get_style_context().add_class("orion-logo-ring")
            logo_wrap.set_valign(Gtk.Align.CENTER)
            if logo_path:
                try:
                    pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(logo_path, 108, 108, True)
                    logo_wrap.add(Gtk.Image.new_from_pixbuf(pb))
                except GLib.Error:
                    logo_wrap.add(Gtk.Image.new_from_icon_name("linux-orion", Gtk.IconSize.DIALOG))
            else:
                logo_wrap.add(Gtk.Image.new_from_icon_name("linux-orion", Gtk.IconSize.DIALOG))
            hero.pack_start(logo_wrap, False, False, 0)

            col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            col.set_valign(Gtk.Align.CENTER)
            badge_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
            badge = Gtk.Label(label="MY ORION  •  RUET CSE EDITION")
            badge.get_style_context().add_class("orion-badge")
            badge_row.pack_start(badge, False, False, 0)
            col.pack_start(badge_row, False, False, 0)
            col.pack_start(self._label("Welcome to Linux Orion", "orion-title"), False, False, 0)
            col.pack_start(self._label("Developed by Md Nushad Jaman Raj (2203068) — Dept. of CSE, RUET", "orion-subtitle"), False, False, 0)
            col.pack_start(self._label(read_os_info(), "orion-sysinfo"), False, False, 4)
            hero.pack_start(col, True, True, 0)

            web_btn = Gtk.Button(label="Open Orion Web Page")
            web_btn.get_style_context().add_class("orion-secondary-btn")
            web_btn.set_valign(Gtk.Align.CENTER)
            web_btn.connect("clicked", lambda *_: launch_detached(["xdg-open", STARTPAGE_URL]))
            hero.pack_end(web_btn, False, False, 0)
            return hero

        def _app_grid(self):
            grid = Gtk.Grid(row_spacing=12, column_spacing=12, column_homogeneous=True)
            apps = [
                ("Visual Studio Code", "C/C++, Python, ARM Cortex-Debug IDE", "Ctrl+Alt+V", lambda: launch_detached(["code"])),
                ("Orion Terminal", "ZSH/Bash shell with crun & stm32-flash", "Ctrl+Alt+T", lambda: launch_detached(["gnome-terminal"])),
                ("Logisim Evolution", "Digital logic circuit design & VHDL", "Ctrl+Alt+L", lambda: launch_detached(["/usr/local/bin/logisim-evolution"])),
                ("KiCad PCB Design", "Schematic capture & multi-layer PCB", "Ctrl+Alt+K", lambda: launch_detached(["kicad"])),
                ("EMU8086 Assembly", "8086 microprocessor emulator / DOSBox", "App Menu", lambda: launch_detached(["/usr/local/bin/emu8086"])),
                ("Keil uVision 5", "ARM & 8051 embedded IDE via Wine", "App Menu", lambda: launch_detached(["/usr/local/bin/keil-uvision5"])),
                ("Engineering Calculator", "Qalculate! radix, hex & unit solver", "Ctrl+Alt+C", lambda: launch_detached(["qalculate-gtk"])),
                ("STM32 / ESP32 Pinout", "Instant ASCII pinout & wiring sheet", "CLI Tool", lambda: open_terminal("orion-pinout stm32")),
                ("Google Chrome", "Web browser with Orion Engineering Start Page", "Dock", lambda: launch_detached(["google-chrome"])),
                ("PDF Document Viewer", "Evince fast PDF reader for manuals & datasheets", "App Menu", lambda: launch_detached(["evince"])),
            ]
            for idx, (title, desc, key, fn) in enumerate(apps):
                btn = Gtk.Button()
                btn.get_style_context().add_class("orion-card-btn")
                box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
                top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
                top.pack_start(self._label(title, "orion-card-title"), True, True, 0)
                k = Gtk.Label(label=key)
                k.get_style_context().add_class("orion-card-key")
                top.pack_end(k, False, False, 0)
                d = self._label(desc, "orion-card-desc")
                d.set_line_wrap(True)
                box.pack_start(top, False, False, 0)
                box.pack_start(d, False, False, 0)
                btn.add(box)
                btn.connect("clicked", lambda _w, handler=fn: handler())
                grid.attach(btn, idx % 2, idx // 2, 1, 1)
            return grid

        def _refresh_lab_controls(self):
            status, _ = get_netlock_status()
            ctx = self.lab_btn.get_style_context()
            ctx.remove_class("orion-secondary-btn")
            ctx.remove_class("orion-locked-btn")
            if status == "locked":
                self.lab_btn.set_label("Flight Mode: LOCKED — Tap to Unlock (Passcode)")
                ctx.add_class("orion-locked-btn")
            elif status == "unlocked":
                self.lab_btn.set_label("Flight Mode: UNLOCKED — Tap to Lock Internet")
                ctx.add_class("orion-secondary-btn")
            else:
                self.lab_btn.set_label("Lab Flight Mode Lock  (Ctrl+Alt+F)")
                ctx.add_class("orion-secondary-btn")

            res = subprocess.run(
                ["gsettings", "get", "org.gnome.desktop.notifications", "show-banners"],
                capture_output=True, text=True, check=False,
            )
            banners = res.stdout.strip() or "true"
            if banners == "false":
                self.focus_btn.set_label("Exam Focus / DND: ON — Tap to Restore")
            else:
                self.focus_btn.set_label("Exam Focus / DND: OFF — Tap to Silence")
            return True

        def _on_flightmode_clicked(self, _btn):
            cmd_flightmode(["--quiet"])
            self._refresh_lab_controls()

        def _on_focus_clicked(self, _btn):
            cmd_focus([])
            self._refresh_lab_controls()

        def _tools_row(self):
            outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
            actions = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12, homogeneous=True)

            self.lab_btn = Gtk.Button(label="Lab Flight Mode")
            self.lab_btn.connect("clicked", self._on_flightmode_clicked)
            actions.pack_start(self.lab_btn, True, True, 0)

            self.focus_btn = Gtk.Button(label="Exam Focus / Do Not Disturb")
            self.focus_btn.get_style_context().add_class("orion-secondary-btn")
            self.focus_btn.connect("clicked", self._on_focus_clicked)
            actions.pack_start(self.focus_btn, True, True, 0)
            outer.pack_start(actions, False, False, 0)

            self._refresh_lab_controls()
            GLib.timeout_add_seconds(3, self._refresh_lab_controls)

            cli_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
            cli_box.get_style_context().add_class("orion-cli-box")
            cli = self._label(
                "CLI Aliases:  crun <file.c>  |  cpprun <file.cpp>  |  pyrun <script.py>  |  serial-monitor  |  stm32-flash <fw.bin>  |  orion-pinout",
                "orion-cli-text",
            )
            cli.set_line_wrap(True)
            cli_box.pack_start(cli, False, False, 0)
            outer.pack_start(cli_box, False, False, 0)
            return outer

        def _footer(self):
            footer = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
            footer.get_style_context().add_class("orion-footer")
            chk = Gtk.CheckButton(label="Show Linux Orion starting window on login")
            chk.set_active(bool(load_cfg().get("show_on_startup", True)))
            chk.connect("toggled", lambda w: save_cfg({**load_cfg(), "show_on_startup": bool(w.get_active())}))
            footer.pack_start(chk, False, False, 0)

            close_btn = Gtk.Button(label="Get Started")
            close_btn.get_style_context().add_class("orion-primary-btn")
            close_btn.connect("clicked", lambda *_: self.close())
            footer.pack_end(close_btn, False, False, 0)
            return footer

    class WelcomeApp(Gtk.Application):
        def __init__(self):
            super().__init__(application_id="org.ruetcse.LinuxOrion.Welcome")
            GLib.set_prgname("orion-welcome")
            GLib.set_application_name("Linux Orion")

        def do_activate(self):
            win = self.props.active_window or WelcomeWindow(self)
            win.present()

    return WelcomeApp().run(None)


COMMANDS = {
    "welcome": cmd_welcome,
    "orion-welcome": cmd_welcome,
    "orion": cmd_welcome,
    "emu8086": cmd_emu8086,
    "keil": cmd_keil,
    "keil-uvision5": cmd_keil,
    "logisim": cmd_logisim,
    "logisim-evolution": cmd_logisim,
    "pinout": cmd_pinout,
    "orion-pinout": cmd_pinout,
    "flightmode": cmd_flightmode,
    "orion-flightmode-toggle": cmd_flightmode,
    "focus": cmd_focus,
    "orion-focus-toggle": cmd_focus,
}


def main():
    prog = os.path.basename(sys.argv[0])
    args = sys.argv[1:]
    if prog in COMMANDS and prog != "orion":
        return COMMANDS[prog](args)
    if args and args[0] in COMMANDS:
        return COMMANDS[args[0]](args[1:])
    return cmd_welcome(args)


if __name__ == "__main__":
    sys.exit(main())
