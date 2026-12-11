#!/usr/bin/env bash
# customize.sh - Unified RUET ORION Chroot Provisioner, Security & Branding Setup
# Executed inside the chroot rootfs by build.sh.
set -euo pipefail

STAGE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ASSETS="$STAGE/assets"
MYOS_NAME="${MYOS_NAME:-RUET ORION}"
MYOS_VERSION="${MYOS_VERSION:-1.0}"
LAB_PASSCODE="${LAB_PASSCODE:-orion-lab-2026}"

export DEBIAN_FRONTEND=noninteractive
export HOME=/root

echo "=========================================================="
echo " Customizing ${MYOS_NAME} ${MYOS_VERSION} (RUET CSE Edition)"
echo "=========================================================="

# Helper: write file with parent directories and permissions
emit_file() {
  local mode="$1" dest="$2"
  install -d -m 0755 "$(dirname "$dest")"
  cat > "$dest"
  chmod "$mode" "$dest"
}

# ==============================================================================
# 1. Package Repositories, Removals & Engineering Toolchain
# ==============================================================================
setup_packages() {
  echo "==> [1/4] Configuring APT repositories & engineering toolchain..."
  if [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then
    sed -i 's/^Components: main restricted$/Components: main restricted universe multiverse/' /etc/apt/sources.list.d/ubuntu.sources
  fi

  apt-get update
  apt-get install -y --no-install-recommends curl ca-certificates gnupg

  install -d -m 0755 /etc/apt/keyrings /etc/default
  if [ ! -f /etc/apt/keyrings/packages.microsoft.gpg ]; then
    curl -fsSL --retry 3 https://packages.microsoft.com/keys/microsoft.asc \
      | gpg --dearmor -o /etc/apt/keyrings/packages.microsoft.gpg
  fi
  echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/packages.microsoft.gpg] https://packages.microsoft.com/repos/code stable main" \
    > /etc/apt/sources.list.d/vscode.list

  if [ ! -f /etc/apt/keyrings/google-chrome.gpg ]; then
    curl -fsSL --retry 3 https://dl.google.com/linux/linux_signing_key.pub \
      | gpg --dearmor -o /etc/apt/keyrings/google-chrome.gpg
  fi
  echo 'repo_add_once="false"' > /etc/default/google-chrome
  echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/google-chrome.gpg] https://dl.google.com/linux/chrome/deb/ stable main" \
    > /etc/apt/sources.list.d/google-chrome.list

  apt-get update

  local to_remove=(aisleriot gnome-mines gnome-mahjongg gnome-sudoku)
  apt-get purge -y "${to_remove[@]}" || true
  apt-get autoremove -y --purge

  local to_install=(
    # Core CLI & Desktop Runtime
    curl wget git vim nano htop btop neofetch tree jq tmux zsh unzip p7zip-full
    ca-certificates software-properties-common zenity libglib2.0-bin dconf-cli evince
    python3-gi gir1.2-gtk-3.0 gir1.2-gdkpixbuf-2.0
    # Networking & Lab Firewall
    net-tools dnsutils iputils-ping rfkill nftables network-manager wireshark tshark
    # Compilers & Debugging
    build-essential gcc g++ gdb make cmake ninja-build valgrind clang clang-format
    # x86 Assembly & Windows Compatibility (EMU8086 / Keil)
    nasm yasm dosbox wine64 wine winetricks
    # Embedded ARM & Serial Tools
    gcc-arm-none-eabi gdb-multiarch binutils-arm-none-eabi libnewlib-arm-none-eabi
    stlink-tools openocd dfu-util picocom minicom putty
    # Java, Logic & Electronics EDA
    openjdk-21-jre kicad pulseview sigrok-cli
    # Scientific Computing
    octave gnuplot qalculate-gtk python3 python3-pip python3-numpy python3-scipy python3-matplotlib
  )
  apt-get install -y --no-install-recommends "${to_install[@]}" || apt-get install -y "${to_install[@]}"

  # Install any pre-downloaded local .deb packages staged from debs/
  if [ -d "$STAGE/debs" ] && compgen -G "$STAGE/debs/*.deb" >/dev/null; then
    echo "==> [1/4] Installing offline packages from debs/..."
    dpkg -i "$STAGE"/debs/*.deb || apt-get install -fy
  fi

  # Guarantee Visual Studio Code is installed (APT primary, direct Microsoft .deb fallback)
  if ! command -v code >/dev/null 2>&1; then
    if ! apt-get install -y code; then
      echo "==> [1/4] APT install of VS Code failed; downloading official Microsoft .deb..."
      curl -fsSL --retry 3 -o /tmp/vscode.deb \
        "https://code.visualstudio.com/sha/download?build=stable&os=linux-deb-x64"
      dpkg -i /tmp/vscode.deb || apt-get install -fy
      rm -f /tmp/vscode.deb
    fi
  fi
  command -v code >/dev/null 2>&1 || {
    echo "ERROR: Visual Studio Code failed to install. Place code_*.deb in debs/ or check network." >&2
    exit 1
  }

  # Guarantee Google Chrome is installed (APT primary, direct Google .deb fallback)
  if ! command -v google-chrome >/dev/null 2>&1 && ! command -v google-chrome-stable >/dev/null 2>&1; then
    if ! apt-get install -y google-chrome-stable; then
      echo "==> [1/4] APT install of Google Chrome failed; downloading official Google .deb..."
      curl -fsSL --retry 3 -o /tmp/google-chrome.deb \
        "https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb"
      dpkg -i /tmp/google-chrome.deb || apt-get install -fy
      rm -f /tmp/google-chrome.deb
    fi
  fi
  if ! command -v google-chrome >/dev/null 2>&1 && ! command -v google-chrome-stable >/dev/null 2>&1; then
    echo "ERROR: Google Chrome failed to install. Place google-chrome*.deb in debs/ or check network." >&2
    exit 1
  fi

  # Guarantee Logisim Evolution is installed (GitHub latest .deb, fallback to v5.1.0)
  if [ ! -x /usr/bin/logisim-evolution ] && [ ! -x /opt/logisim-evolution/bin/logisim-evolution ]; then
    local logisim_url
    logisim_url="$(python3 -c '
import json, urllib.request
try:
    with urllib.request.urlopen("https://api.github.com/repos/logisim-evolution/logisim-evolution/releases/latest", timeout=15) as r:
        data = json.load(r)
    for a in data.get("assets", []):
        if a.get("name", "").endswith("_amd64.deb"):
            print(a["browser_download_url"])
            break
except Exception:
    pass
' 2>/dev/null || true)"
    logisim_url="${logisim_url:-https://github.com/logisim-evolution/logisim-evolution/releases/download/v5.1.0/logisim-evolution_5.1.0_amd64.deb}"
    echo "==> [1/4] Installing Logisim Evolution from $logisim_url..."
    curl -fsSL --retry 3 -o /tmp/logisim-evolution.deb "$logisim_url"
    dpkg -i /tmp/logisim-evolution.deb || apt-get install -fy
    rm -f /tmp/logisim-evolution.deb
  fi

  # Verify all required applications & engineering tools are present
  local missing=()
  for req_cmd in code evince kicad qalculate-gtk qalc octave arm-none-eabi-gcc st-flash openocd wine dosbox nasm python3 nft; do
    command -v "$req_cmd" >/dev/null 2>&1 || missing+=("$req_cmd")
  done
  if [ ! -x /usr/bin/logisim-evolution ] && [ ! -x /opt/logisim-evolution/bin/logisim-evolution ]; then
    missing+=("logisim-evolution")
  fi
  if [ "${#missing[@]}" -gt 0 ]; then
    echo "ERROR: Required engineering apps missing after setup_packages: ${missing[*]}" >&2
    exit 1
  fi
  echo "==> [1/4] Verified all engineering apps & toolchains installed!"
}

# ==============================================================================
# 2. Orion App Runtime, Browser Start Page & Shell Helpers
# ==============================================================================
install_orion_runtime() {
  echo "==> [2/4] Installing RUET ORION runtime, start page & shell helpers..."
  install -d -m 0755 /usr/local/bin
  install -m 0755 "$STAGE/orion-app.py" /usr/local/bin/orion

  for alias_cmd in orion-welcome emu8086 keil-uvision5 logisim-evolution orion-pinout orion-flightmode-toggle orion-focus-toggle; do
    ln -sf /usr/local/bin/orion "/usr/local/bin/$alias_cmd"
  done

  install -d -m 0755 /usr/share/linux-orion/startpage
  install -m 0644 "$STAGE/startpage.html" /usr/share/linux-orion/startpage/index.html

  local ff_policy='{
  "policies": {
    "Homepage": {
      "URL": "file:///usr/share/linux-orion/startpage/index.html",
      "Locked": false,
      "StartPage": "homepage"
    },
    "OverrideFirstRunPage": "file:///usr/share/linux-orion/startpage/index.html"
  }
}'
  emit_file 0644 /etc/firefox/policies/policies.json <<< "$ff_policy"
  emit_file 0644 /usr/lib/firefox/distribution/policies.json <<< "$ff_policy"

  emit_file 0644 /etc/opt/chrome/policies/recommended/orion.json << 'EOF'
{
  "HomepageLocation": "file:///usr/share/linux-orion/startpage/index.html",
  "HomepageIsNewTabPage": false,
  "ShowHomeButton": true,
  "RestoreOnStartup": 4,
  "RestoreOnStartupURLs": [
    "file:///usr/share/linux-orion/startpage/index.html"
  ]
}
EOF

  emit_file 0644 /etc/xdg/mimeapps.list << 'EOF'
[Default Applications]
application/pdf=org.gnome.Evince.desktop;
application/x-bzpdf=org.gnome.Evince.desktop;
application/x-gzpdf=org.gnome.Evince.desktop;
application/x-xzpdf=org.gnome.Evince.desktop;
EOF

  emit_file 0644 /etc/motd << 'EOF'

  ____  _   _ _____ _____    ___  ____  ___ ___  _   _
 |  _ \| | | | ____|_   _|  / _ \|  _ \|_ _/ _ \| \ | |
 | |_) | | | |  _|   | |   | | | | |_) || | | | |  \| |
 |  _ <| |_| | |___  | |   | |_| |  _ < | | |_| | |\  |
 |_| \_\\___/|_____| |_|    \___/|_| \_\___\___/|_| \_|

 Welcome to RUET ORION! (RUET CSE Engineering Edition)
EOF

  emit_file 0644 /etc/profile.d/orion-engineering.sh << 'EOF'
# /etc/profile.d/orion-engineering.sh - Quick engineering shell helpers
crun() {
  [ -n "${1:-}" ] || { echo "Usage: crun <source.c> [args...]"; return 1; }
  local src="$1" bin="${1%.*}"; shift
  gcc -Wall -Wextra -O2 "$src" -o "$bin" -lm && "./$bin" "$@"
}
cpprun() {
  [ -n "${1:-}" ] || { echo "Usage: cpprun <source.cpp> [args...]"; return 1; }
  local src="$1" bin="${1%.*}"; shift
  g++ -Wall -Wextra -std=c++20 "$src" -o "$bin" && "./$bin" "$@"
}
pyrun() {
  [ -n "${1:-}" ] || { echo "Usage: pyrun <script.py> [args...]"; return 1; }
  python3 "$@"
}
serial-monitor() {
  local port="${1:-/dev/ttyUSB0}" baud="${2:-115200}"
  [ ! -e "$port" ] && [ -e /dev/ttyACM0 ] && port="/dev/ttyACM0"
  echo "Opening $port at $baud baud (Ctrl+A then Ctrl+X to exit)..."
  picocom -b "$baud" "$port"
}
stm32-flash() {
  [ -n "${1:-}" ] || { echo "Usage: stm32-flash <firmware.bin> [0x8000000]"; return 1; }
  st-flash write "$1" "${2:-0x8000000}"
}
export -f crun cpprun pyrun serial-monitor stm32-flash 2>/dev/null || true
EOF
}

# ==============================================================================
# 3. Embedded Hardware Udev Rules & Passcode-Locked Lab Netlock
# ==============================================================================
install_security_and_hardware() {
  echo "==> [3/4] Configuring hardware udev rules & Lab Flight Mode lock..."
  groupadd -f plugdev
  groupadd -f dialout
  groupadd -f wireshark

  emit_file 0644 /etc/udev/rules.d/49-stlink.rules << 'EOF'
# ST-Link V1/V2/V3, STM32 DFU, RP2040 Picoprobe & Saleae/Sigrok FX2
SUBSYSTEMS=="usb", ATTRS{idVendor}=="0483", ATTRS{idProduct}=="3744", MODE="0666", GROUP="plugdev"
SUBSYSTEMS=="usb", ATTRS{idVendor}=="0483", ATTRS{idProduct}=="3748", MODE="0666", GROUP="plugdev"
SUBSYSTEMS=="usb", ATTRS{idVendor}=="0483", ATTRS{idProduct}=="374b", MODE="0666", GROUP="plugdev"
SUBSYSTEMS=="usb", ATTRS{idVendor}=="0483", ATTRS{idProduct}=="3752", MODE="0666", GROUP="plugdev"
SUBSYSTEMS=="usb", ATTRS{idVendor}=="0483", ATTRS{idProduct}=="374d", MODE="0666", GROUP="plugdev"
SUBSYSTEMS=="usb", ATTRS{idVendor}=="0483", ATTRS{idProduct}=="374e", MODE="0666", GROUP="plugdev"
SUBSYSTEMS=="usb", ATTRS{idVendor}=="0483", ATTRS{idProduct}=="374f", MODE="0666", GROUP="plugdev"
SUBSYSTEMS=="usb", ATTRS{idVendor}=="0483", ATTRS{idProduct}=="3753", MODE="0666", GROUP="plugdev"
SUBSYSTEMS=="usb", ATTRS{idVendor}=="0483", ATTRS{idProduct}=="3754", MODE="0666", GROUP="plugdev"
SUBSYSTEMS=="usb", ATTRS{idVendor}=="0483", ATTRS{idProduct}=="df11", MODE="0666", GROUP="plugdev"
SUBSYSTEMS=="usb", ATTRS{idVendor}=="2e8a", ATTRS{idProduct}=="0004", MODE="0666", GROUP="plugdev"
SUBSYSTEMS=="usb", ATTRS{idVendor}=="0925", ATTRS{idProduct}=="3881", MODE="0666", GROUP="plugdev"
EOF

  mkdir -p /etc/orion-lab /etc/polkit-1/rules.d
  chmod 0755 /etc/orion-lab

  emit_file 0644 /etc/orion-lab/50-orion-netlock.rules.template << 'EOF'
/* Prevents non-root users from re-enabling networking while Lab Flight Mode is locked. */
polkit.addRule(function(action, subject) {
    if (subject.user === "root") return undefined;
    if (action.id.indexOf("org.freedesktop.NetworkManager.") === 0) return polkit.Result.NO;
    if (action.id === "org.freedesktop.systemd1.manage-units") {
        var unit = action.lookup("unit");
        if (unit === "orion-netlock.service" || unit === "NetworkManager.service" || unit === "wpa_supplicant.service") {
            return polkit.Result.NO;
        }
    }
});
EOF

  emit_file 0440 /etc/sudoers.d/orion-netlock << 'EOF'
ALL ALL=(root) NOPASSWD: /usr/local/sbin/orion-netlock lock, /usr/local/sbin/orion-netlock unlock, /usr/local/sbin/orion-netlock status
EOF
  command -v visudo >/dev/null 2>&1 && visudo -cf /etc/sudoers.d/orion-netlock

  emit_file 0644 /etc/systemd/system/orion-netlock.service << 'EOF'
[Unit]
Description=RUET ORION Lab Flight Mode & Network Lock
After=NetworkManager.service nftables.service
Wants=NetworkManager.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/orion-netlock apply-boot
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

  emit_file 0750 /usr/local/sbin/orion-lab-passwd << 'EOF'
#!/usr/bin/env bash
set -euo pipefail
STATE_DIR="/etc/orion-lab"
HASH_FILE="$STATE_DIR/passcode.hash"
[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo orion-lab-passwd" >&2; exit 1; }
PASS=""
if [ "${1:-}" = "--stdin" ]; then
  IFS= read -r PASS || true
  PASS="${PASS%$'\r'}"
elif [ -z "${1:-}" ]; then
  read -rsp "Enter new supervisor lab passcode: " PASS; echo
  read -rsp "Confirm supervisor lab passcode: " PASS_CONFIRM; echo
  [ "$PASS" = "$PASS_CONFIRM" ] || { echo "Passcodes do not match." >&2; exit 1; }
else
  echo "Usage: sudo orion-lab-passwd [--stdin]" >&2; exit 1
fi
[ -n "$PASS" ] || { echo "Passcode cannot be empty." >&2; exit 1; }
mkdir -p "$STATE_DIR" && chmod 0755 "$STATE_DIR"
printf '%s\n' "$PASS" | python3 -c '
import hashlib, os, sys
p = sys.stdin.readline().rstrip("\r\n")
if not p: sys.exit(1)
salt = os.urandom(16)
dig = hashlib.pbkdf2_hmac("sha256", p.encode(), salt, 200000)
tmp = sys.argv[1] + ".tmp"
with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as fh:
    fh.write(f"pbkdf2_sha256$200000${salt.hex()}${dig.hex()}\n")
os.replace(tmp, sys.argv[1])
' "$HASH_FILE"
echo "Supervisor lab passcode updated in $HASH_FILE"
EOF

  emit_file 0755 /usr/local/sbin/orion-netlock << 'EOF'
#!/usr/bin/env bash
set -euo pipefail
STATE_DIR="/etc/orion-lab"
LOCK_FILE="$STATE_DIR/locked"
HASH_FILE="$STATE_DIR/passcode.hash"
POLKIT_TPL="$STATE_DIR/50-orion-netlock.rules.template"
POLKIT_ACT="/etc/polkit-1/rules.d/50-orion-netlock.rules"
[ "$(id -u)" -eq 0 ] || { echo "orion-netlock must run as root." >&2; exit 1; }

apply_rules() {
  mkdir -p "$STATE_DIR" /etc/polkit-1/rules.d
  [ -f "$POLKIT_TPL" ] && install -m 0644 "$POLKIT_TPL" "$POLKIT_ACT"
  command -v rfkill >/dev/null 2>&1 && rfkill block all || true
  if command -v nmcli >/dev/null 2>&1; then
    nmcli radio all off || true
    nmcli networking off || true
  fi
  if command -v nft >/dev/null 2>&1; then
    nft delete table inet orion_netlock 2>/dev/null || true
    nft -f - << 'NFT'
table inet orion_netlock {
  chain input   { type filter hook input priority -10;   policy drop; iifname "lo" accept; }
  chain forward { type filter hook forward priority -10; policy drop; }
  chain output  { type filter hook output priority -10;  policy drop; oifname "lo" accept; }
}
NFT
  fi
}

verify_passcode() {
  [ -f "$HASH_FILE" ] || { echo "Passcode hash missing." >&2; return 1; }
  python3 -c '
import hashlib, hmac, sys
cand = sys.stdin.readline().rstrip("\r\n")
parts = open(sys.argv[1]).read().strip().split("$")
if not cand or len(parts) != 4 or parts[0] != "pbkdf2_sha256": sys.exit(1)
got = hashlib.pbkdf2_hmac("sha256", cand.encode(), bytes.fromhex(parts[2]), int(parts[1]))
sys.exit(0 if hmac.compare_digest(got, bytes.fromhex(parts[3])) else 1)
' "$HASH_FILE" || { sleep 1; return 1; }
}

case "${1:-}" in
  lock)
    mkdir -p "$STATE_DIR"
    date -u '+%Y-%m-%dT%H:%M:%SZ' > "$LOCK_FILE" && chmod 0644 "$LOCK_FILE"
    apply_rules; echo "Flight Mode LOCKED" ;;
  unlock)
    verify_passcode || { echo "Invalid supervisor passcode." >&2; exit 1; }
    rm -f "$LOCK_FILE" "$POLKIT_ACT"
    command -v nft >/dev/null 2>&1 && nft delete table inet orion_netlock 2>/dev/null || true
    command -v rfkill >/dev/null 2>&1 && rfkill unblock all || true
    if command -v nmcli >/dev/null 2>&1; then
      nmcli networking on || true; nmcli radio all on || true
    fi
    echo "Flight Mode UNLOCKED" ;;
  status)
    [ -f "$LOCK_FILE" ] && echo "locked" || echo "unlocked" ;;
  apply-boot)
    [ -f "$LOCK_FILE" ] && apply_rules || true ;;
  *)
    echo "Usage: orion-netlock {lock|unlock|status|apply-boot}" >&2; exit 1 ;;
esac
EOF

  printf '%s\n' "$LAB_PASSCODE" | /usr/local/sbin/orion-lab-passwd --stdin
  command -v systemctl >/dev/null 2>&1 && systemctl enable orion-netlock.service || true
}

# ==============================================================================
# 4. Circular Logo Deployment, Wallpapers, Launchers, GSettings & OS Identity
# ==============================================================================
install_branding_and_desktop() {
  echo "==> [4/4] Applying RUET circular logo branding, wallpapers, launchers & schemas..."
  install -d -m 0755 /usr/share/backgrounds/linux-orion /usr/share/pixmaps /usr/share/plymouth/themes/spinner
  install -m 0644 "$ASSETS/defaultwallpaper.jpeg" /usr/share/backgrounds/linux-orion/defaultwallpaper.jpeg
  install -m 0644 "$ASSETS/ruet-cse-orion.jpg" /usr/share/backgrounds/linux-orion/ruet-cse-orion.jpg
  install -m 0644 "$ASSETS/orion-engineering.jpg" /usr/share/backgrounds/linux-orion/orion-engineering.jpg

  # Core pixmaps & Plymouth splash branding
  install -m 0644 "$ASSETS/linux-orion.svg" /usr/share/pixmaps/linux-orion.svg
  install -m 0644 "$ASSETS/linux-orion.svg" /usr/share/pixmaps/ubuntu-logo.svg
  install -m 0644 "$ASSETS/linux-orion-login.svg" /usr/share/pixmaps/linux-orion-login.svg
  install -m 0644 "$ASSETS/linux-orion-login.svg" /usr/share/pixmaps/ubuntu-logo-text.svg
  install -m 0644 "$ASSETS/linux-orion-login-dark.svg" /usr/share/pixmaps/ubuntu-logo-text-dark.svg
  install -m 0644 "$ASSETS/linux-orion-login.png" /usr/share/pixmaps/linux-orion-login.png
  install -m 0644 "$ASSETS/linux-orion-login.png" /usr/share/pixmaps/ubuntu-logo-text.png
  install -m 0644 "$ASSETS/linux-orion-login-dark.png" /usr/share/pixmaps/ubuntu-logo-text-dark.png
  install -m 0644 "$ASSETS/linux-orion-login.png" /usr/share/plymouth/ubuntu-logo.png
  install -m 0644 "$ASSETS/linux-orion-login.png" /usr/share/plymouth/themes/spinner/watermark.png
  if [ -d /usr/share/plymouth/themes/ubuntu-logo ]; then
    install -m 0644 "$ASSETS/linux-orion-login.png" /usr/share/plymouth/themes/ubuntu-logo/ubuntu-logo.png
  fi

  # Generate scaled circular icon sizes (16..512) cleanly from 512px master PNG
  python3 - "$ASSETS/linux-orion.png" << 'PY'
import os, shutil, sys
src = sys.argv[1]
sizes = [16, 24, 32, 48, 64, 128, 256, 512]
try:
    import gi
    gi.require_version("GdkPixbuf", "2.0")
    from gi.repository import GdkPixbuf
    use_pixbuf = True
except Exception:
    use_pixbuf = False

def save_icon(size, dest):
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    if use_pixbuf:
        pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(src, size, size, True)
        pb.savev(dest, "png", [], [])
    else:
        shutil.copy2(src, dest)

for s in sizes:
    save_icon(s, f"/usr/share/icons/hicolor/{s}x{s}/apps/linux-orion.png")
    if s in (48, 128, 256):
        for theme in ("hicolor", "Yaru"):
            for name in ("start-here", "distributor-logo"):
                save_icon(s, f"/usr/share/icons/{theme}/{s}x{s}/places/{name}.png")

save_icon(256, "/usr/share/pixmaps/linux-orion.png")
save_icon(256, "/usr/share/pixmaps/ubuntu-logo-icon.png")
save_icon(256, "/usr/share/plymouth/themes/spinner/bgrt-fallback.png")
PY

  for theme in hicolor Yaru; do
    install -d -m 0755 "/usr/share/icons/$theme/scalable/apps" "/usr/share/icons/$theme/scalable/places"
    install -m 0644 "$ASSETS/linux-orion.svg" "/usr/share/icons/$theme/scalable/apps/ubuntu-logo-icon.svg"
    install -m 0644 "$ASSETS/linux-orion.svg" "/usr/share/icons/$theme/scalable/places/start-here.svg"
    install -m 0644 "$ASSETS/linux-orion.svg" "/usr/share/icons/$theme/scalable/places/distributor-logo.svg"
  done
  install -m 0644 "$ASSETS/linux-orion.svg" /usr/share/icons/hicolor/scalable/apps/linux-orion.svg

  if [ -d /usr/share/icons/Yaru ]; then
    while IFS= read -r target; do
      cp -f /usr/share/pixmaps/linux-orion.png "$target"
    done < <(find /usr/share/icons/Yaru -type f \( -name 'start-here.png' -o -name 'distributor-logo.png' -o -name 'ubuntu-logo-icon.png' \) 2>/dev/null || true)
    while IFS= read -r target; do
      cp -f /usr/share/pixmaps/linux-orion.svg "$target"
    done < <(find /usr/share/icons/Yaru -type f \( -name 'start-here.svg' -o -name 'distributor-logo.svg' -o -name 'ubuntu-logo-icon.svg' \) 2>/dev/null || true)
  fi

  # Wallpapers XML
  emit_file 0644 /usr/share/gnome-background-properties/linux-orion-wallpapers.xml << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE wallpapers SYSTEM "gnome-wp-list.dtd">
<wallpapers>
  <wallpaper deleted="false">
    <name>RUET ORION — Campus Gate (Default)</name>
    <filename>/usr/share/backgrounds/linux-orion/defaultwallpaper.jpeg</filename>
    <options>zoom</options>
    <shade_type>solid</shade_type>
    <pcolor>#e2e8f0</pcolor>
    <scolor>#0e2a47</scolor>
  </wallpaper>
  <wallpaper deleted="false">
    <name>RUET ORION — RUET CSE</name>
    <filename>/usr/share/backgrounds/linux-orion/ruet-cse-orion.jpg</filename>
    <options>zoom</options>
    <shade_type>solid</shade_type>
    <pcolor>#e2e8f0</pcolor>
    <scolor>#0e2a47</scolor>
  </wallpaper>
  <wallpaper deleted="false">
    <name>RUET ORION — Engineering Dark</name>
    <filename>/usr/share/backgrounds/linux-orion/orion-engineering.jpg</filename>
    <options>zoom</options>
    <shade_type>solid</shade_type>
    <pcolor>#030712</pcolor>
    <scolor>#0e2a47</scolor>
  </wallpaper>
</wallpapers>
EOF

  # Desktop entries & Autostart starting window
  emit_file 0644 /usr/share/applications/orion-welcome.desktop << 'EOF'
[Desktop Entry]
Name=RUET ORION
GenericName=Starting Window & Engineering Hub
Comment=RUET ORION starting page, quick app launcher, and engineering controls
Exec=/usr/local/bin/orion-welcome
Icon=linux-orion
Terminal=false
Type=Application
Categories=System;Utility;Engineering;Development;
Keywords=ruet;orion;welcome;start;cse;engineering;
StartupNotify=true
StartupWMClass=orion-welcome
EOF

  emit_file 0644 /etc/xdg/autostart/orion-welcome.desktop << 'EOF'
[Desktop Entry]
Type=Application
Name=RUET ORION Starting Window
Comment=Launch the RUET ORION starting page on desktop login
Exec=/usr/local/bin/orion-welcome --autostart
Icon=linux-orion
Terminal=false
Categories=System;Utility;
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=2
NoDisplay=true
StartupWMClass=orion-welcome
EOF

  emit_file 0644 /usr/share/applications/orion-pinout.desktop << 'EOF'
[Desktop Entry]
Name=Orion Pinout Reference
Comment=STM32, Arduino, ESP32 & Raspberry Pi Pico pinout reference
Exec=bash -lc "/usr/local/bin/orion-pinout; echo; read -rp 'Press Enter to close...'"
Icon=linux-orion
Terminal=true
Type=Application
Categories=Development;Electronics;Engineering;
Keywords=pinout;stm32;arduino;esp32;pico;gpio;
EOF

  emit_file 0644 /usr/share/applications/orion-flightmode.desktop << 'EOF'
[Desktop Entry]
Name=Lab Flight Mode
Comment=Lock or unlock internet & radios with supervisor passcode UI
Exec=/usr/local/bin/orion-flightmode-toggle
Icon=preferences-system-network
Terminal=false
StartupNotify=false
Type=Application
Categories=System;Settings;
Keywords=flight;network;lock;exam;lab;orion;
EOF

  emit_file 0644 /usr/share/applications/orion-focus.desktop << 'EOF'
[Desktop Entry]
Name=Orion Exam Focus Mode
Comment=Toggle Do Not Disturb Exam Focus Mode (Ctrl+Alt+D)
Exec=/usr/local/bin/orion-focus-toggle
Icon=linux-orion
Terminal=false
Type=Application
Categories=System;Utility;
Keywords=focus;dnd;exam;orion;
EOF

  emit_file 0644 /usr/share/applications/emu8086.desktop << 'EOF'
[Desktop Entry]
Name=EMU8086 Microprocessor Emulator
Comment=8086 Microprocessor Emulator & Integrated Assembler
Exec=/usr/local/bin/emu8086
Icon=linux-orion
Terminal=false
Type=Application
Categories=Development;Education;Electronics;Engineering;
Keywords=8086;assembly;microprocessor;emu;
EOF

  emit_file 0644 /usr/share/applications/keil-uvision5.desktop << 'EOF'
[Desktop Entry]
Name=Keil uVision 5
Comment=Embedded Development IDE for ARM & 8051 (Wine)
Exec=/usr/local/bin/keil-uvision5
Icon=linux-orion
Terminal=false
Type=Application
Categories=Development;Electronics;Engineering;
Keywords=keil;uvision;arm;cortex;8051;stm32;
EOF

  emit_file 0644 /usr/share/applications/logisim-evolution.desktop << 'EOF'
[Desktop Entry]
Name=Logisim Evolution
Comment=Digital Logic Circuit Design & Simulation
Exec=/usr/local/bin/logisim-evolution
Icon=applications-electronics
Terminal=false
Type=Application
Categories=Development;Education;Electronics;Engineering;
Keywords=digital;logic;circuit;gates;simulation;vhdl;
EOF

  # GNOME GSettings & GDM3 Greeter Defaults (including :ubuntu session overrides)
  emit_file 0644 /usr/share/glib-2.0/schemas/99_linux_orion.gschema.override << 'EOF'
[org.gnome.desktop.background]
picture-uri='file:///usr/share/backgrounds/linux-orion/defaultwallpaper.jpeg'
picture-uri-dark='file:///usr/share/backgrounds/linux-orion/defaultwallpaper.jpeg'
picture-options='zoom'

[org.gnome.desktop.background:ubuntu]
picture-uri='file:///usr/share/backgrounds/linux-orion/defaultwallpaper.jpeg'
picture-uri-dark='file:///usr/share/backgrounds/linux-orion/defaultwallpaper.jpeg'
picture-options='zoom'
show-desktop-icons=true

[org.gnome.desktop.background:GNOME-Greeter]
picture-uri='file:///usr/share/backgrounds/linux-orion/defaultwallpaper.jpeg'
picture-uri-dark='file:///usr/share/backgrounds/linux-orion/defaultwallpaper.jpeg'
picture-options='zoom'
show-desktop-icons=false

[org.gnome.desktop.screensaver]
picture-uri='file:///usr/share/backgrounds/linux-orion/defaultwallpaper.jpeg'

[org.gnome.desktop.screensaver:ubuntu]
picture-uri='file:///usr/share/backgrounds/linux-orion/defaultwallpaper.jpeg'

[org.gnome.desktop.interface]
color-scheme='prefer-dark'
gtk-theme='Yaru-dark'
icon-theme='Yaru'

[org.gnome.desktop.interface:ubuntu]
color-scheme='prefer-dark'
gtk-theme='Yaru-dark'
icon-theme='Yaru'

[org.gnome.desktop.interface:GNOME-Greeter]
color-scheme='prefer-dark'
gtk-theme='Yaru-dark'
icon-theme='Yaru'

[org.gnome.login-screen]
logo='/usr/share/pixmaps/linux-orion-login.png'

[org.gnome.desktop.wm.keybindings:ubuntu]
show-desktop=['<Primary><Super>d', '<Super>d']

[org.gnome.shell]
favorite-apps=['orion-welcome.desktop', 'orion-flightmode.desktop', 'code.desktop', 'org.gnome.Terminal.desktop', 'org.gnome.Nautilus.desktop', 'google-chrome.desktop', 'firefox_firefox.desktop', 'logisim-evolution.desktop', 'org.kicad.kicad.desktop']

[org.gnome.shell:ubuntu]
favorite-apps=['orion-welcome.desktop', 'orion-flightmode.desktop', 'code.desktop', 'org.gnome.Terminal.desktop', 'org.gnome.Nautilus.desktop', 'google-chrome.desktop', 'firefox_firefox.desktop', 'logisim-evolution.desktop', 'org.kicad.kicad.desktop']
EOF

  # Relocatable custom keybinding schemas are ignored by glib-compile-schemas inside
  # .gschema.override; configure them via the system dconf database instead.
  install -d -m 0755 /etc/dconf/profile /etc/dconf/db/local.d
  if [ ! -f /etc/dconf/profile/user ]; then
    emit_file 0644 /etc/dconf/profile/user << 'EOF'
user-db:user
system-db:local
EOF
  else
    grep -q '^user-db:user$' /etc/dconf/profile/user || echo 'user-db:user' >> /etc/dconf/profile/user
    grep -q '^system-db:local$' /etc/dconf/profile/user || echo 'system-db:local' >> /etc/dconf/profile/user
  fi

  emit_file 0644 /etc/dconf/db/local.d/00-orion-keybindings << 'EOF'
[org/gnome/settings-daemon/plugins/media-keys]
custom-keybindings=['/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/', '/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom1/', '/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom2/', '/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom3/', '/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom4/', '/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom5/', '/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom6/']

[org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0]
name='VS Code'
command='code'
binding='<Control><Alt>v'

[org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom1]
name='Lab Flight Mode Lock'
command='/usr/local/bin/orion-flightmode-toggle'
binding='<Control><Alt>f'

[org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom2]
name='Orion Terminal'
command='gnome-terminal'
binding='<Control><Alt>t'

[org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom3]
name='Engineering Calculator'
command='qalculate-gtk'
binding='<Control><Alt>c'

[org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom4]
name='Exam Focus / Do Not Disturb'
command='/usr/local/bin/orion-focus-toggle'
binding='<Control><Alt>d'

[org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom5]
name='Logisim Evolution'
command='/usr/local/bin/logisim-evolution'
binding='<Control><Alt>l'

[org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom6]
name='KiCad PCB Design'
command='kicad'
binding='<Control><Alt>k'
EOF

  emit_file 0644 /etc/gdm3/greeter.dconf-defaults << EOF
[org/gnome/login-screen]
logo='/usr/share/pixmaps/linux-orion-login.png'
banner-message-enable=true
banner-message-text='${MYOS_NAME} ${MYOS_VERSION} — RUET CSE Engineering Edition'
EOF

  # OS Identity
  if [ -f /etc/os-release ]; then
    sed -i "s/^PRETTY_NAME=.*/PRETTY_NAME=\"${MYOS_NAME} ${MYOS_VERSION} (RUET CSE Engineering Edition)\"/" /etc/os-release
    sed -i "s/^NAME=.*/NAME=\"${MYOS_NAME}\"/" /etc/os-release
    sed -i "s/^VERSION=.*/VERSION=\"${MYOS_VERSION}\"/" /etc/os-release
    if grep -q '^LOGO=' /etc/os-release; then
      sed -i 's/^LOGO=.*/LOGO="linux-orion"/' /etc/os-release
    else
      echo 'LOGO="linux-orion"' >> /etc/os-release
    fi
  fi
  if [ -f /etc/lsb-release ]; then
    sed -i "s/^DISTRIB_DESCRIPTION=.*/DISTRIB_DESCRIPTION=\"${MYOS_NAME} ${MYOS_VERSION} Engineering Edition\"/" /etc/lsb-release
    sed -i "s/^DISTRIB_ID=.*/DISTRIB_ID=\"${MYOS_NAME}\"/" /etc/lsb-release
  fi
  echo "${MYOS_NAME} ${MYOS_VERSION} (RUET CSE Edition) \n \l" > /etc/issue
  echo "${MYOS_NAME} ${MYOS_VERSION}" > /etc/issue.net

  # Compile caches & initramfs
  [ -d /usr/share/glib-2.0/schemas ] && glib-compile-schemas /usr/share/glib-2.0/schemas
  command -v dconf >/dev/null 2>&1 && dconf update || true
  command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database /usr/share/applications || true
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    for icon_dir in /usr/share/icons/hicolor /usr/share/icons/Yaru; do
      [ -d "$icon_dir" ] && gtk-update-icon-cache -f -t "$icon_dir" || true
    done
  fi
  if command -v update-initramfs >/dev/null 2>&1 && [ -d /lib/modules ]; then
    update-initramfs -u -k all || true
  fi
}

setup_packages
install_orion_runtime
install_security_and_hardware
install_branding_and_desktop

echo "==> Cleaning APT and temporary caches..."
apt-get clean
rm -rf /var/lib/apt/lists/*
find /tmp /var/tmp -mindepth 1 -maxdepth 1 ! -name 'myos-build' -exec rm -rf {} + 2>/dev/null || true

echo "==> ${MYOS_NAME} ${MYOS_VERSION} Customization Complete!"
