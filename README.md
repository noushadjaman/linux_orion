# RUET ORION — Live ISO Remastering Toolkit

**RUET ORION** (RUET CSE Engineering Edition) remasters an official Ubuntu 24.04 Desktop ISO into a pre-configured engineering workstation featuring the official circular RUET emblem, custom RUET ORION campus gate wallpaper, a GTK3 starting window, offline browser starting page, embedded hardware rules, and passcode-locked Lab Flight Mode.

---

## Clean 4-File Architecture

```text
linux_orion/
├── build.sh          # Host/WSL2 ISO build orchestrator & configuration
├── customize.sh      # Chroot provisioner: APT packages, netlock security, branding & configs
├── orion-app.py      # Unified desktop Starting Window (GTK3) & engineering CLI/GUI tools
├── startpage.html    # Offline browser starting page (Chrome & Firefox Start Page)
├── assets/           # Canonical circular logos & wallpapers
└── debs/             # Optional offline .deb installers (auto-installed during build)
```

---

## Build Instructions

### From Windows PowerShell (via WSL2 Ubuntu)
```powershell
wsl -d Ubuntu -e bash -c "cd /mnt/c/linux_orion && sudo ./build.sh"
```

### Directly inside Linux / WSL2
```bash
sudo ./build.sh
```

`build.sh` automatically detects WSL2 (placing the working directory at `/var/tmp/orion-work` on native ext4 for speed), installs missing host tools (`xorriso`, `squashfs-tools`, `curl`), downloads and verifies the base Ubuntu ISO, runs `customize.sh` inside the chroot, brands GRUB, and writes the final bootable ISO + `.sha256` into `output/`.

---

## Configuration Overrides

Defaults are defined at the top of `build.sh` and can be overridden via environment variables:

```bash
sudo MYOS_VERSION="1.1" SQUASHFS_COMP="xz" LAB_PASSCODE="my-lab-pass" ./build.sh
```

---

## Lab Flight Mode & Pre-Installed Suite

- **Pre-Installed Engineering Tools**: Google Chrome (`google-chrome-stable`), Document Viewer PDF reader (`evince`), VS Code (`code`), Logisim Evolution, KiCad, EMU8086 / Keil uVision 5 (Wine + DOSBox), `gcc`/`g++`/`gdb`/`valgrind`, `nasm`/`yasm`, STM32 ARM (`gcc-arm-none-eabi`, `openocd`, `stlink-tools`, `49-stlink.rules`), `pulseview`/`sigrok-cli`, GNU Octave, `qalculate-gtk`/`qalc`, and Python scientific libraries.
- **Passcode-Locked Lab Flight Mode**:
  - Click **Lab Flight Mode** on the Ubuntu Dock or inside the **RUET ORION** starting window (or press `Ctrl+Alt+F`) to lock Wi-Fi, Bluetooth, and non-loopback network traffic (`rfkill` + `nmcli` + Polkit + `nftables`).
  - Clicking it again opens a GTK3 **Supervisor Unlock** dialog; default passcode is **`orion-lab-2026`** (hashed into `/etc/orion-lab/passcode.hash`).
  - Teachers/admins can update the passcode per lab anytime with `sudo orion-lab-passwd` (students should use a standard non-`sudo` account in lab environments).
