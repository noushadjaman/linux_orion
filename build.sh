#!/usr/bin/env bash
# build.sh - Unified Linux Orion ISO Remastering Orchestrator (Host + WSL2)
# Usage: sudo ./build.sh
set -euo pipefail

# ==============================================================================
# 1. Distribution & Build Configuration (override via environment if desired)
# ==============================================================================
MYOS_NAME="${MYOS_NAME:-Linux Orion}"
MYOS_VERSION="${MYOS_VERSION:-1.0}"
UBUNTU_BASE_URL="${UBUNTU_BASE_URL:-https://releases.ubuntu.com/24.04}"
ISO_NAME="${ISO_NAME:-ubuntu-24.04.4-desktop-amd64.iso}"
SQUASHFS_COMP="${SQUASHFS_COMP:-zstd}"    # 'zstd' (fast) or 'xz' (smallest ISO)
LAB_PASSCODE="${LAB_PASSCODE:-orion-lab-2026}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

# Auto-elevate to root when invoked by a normal user
if [ "$EUID" -ne 0 ]; then
  exec sudo \
    MYOS_NAME="$MYOS_NAME" \
    MYOS_VERSION="$MYOS_VERSION" \
    UBUNTU_BASE_URL="$UBUNTU_BASE_URL" \
    ISO_NAME="$ISO_NAME" \
    SQUASHFS_COMP="$SQUASHFS_COMP" \
    LAB_PASSCODE="$LAB_PASSCODE" \
    "$0" "$@"
fi

# On WSL2, keep SquashFS extraction/repacking on native ext4 (/var/tmp) for 8x+ speed
if [ -z "${WORK_DIR:-}" ]; then
  if grep -qi microsoft /proc/version 2>/dev/null; then
    WORK_DIR="/var/tmp/orion-work"
  else
    WORK_DIR="$ROOT_DIR/work"
  fi
fi

DOWNLOAD_DIR="${DOWNLOAD_DIR:-$ROOT_DIR/downloads}"
OUTPUT_DIR="${OUTPUT_DIR:-$ROOT_DIR/output}"
ROOTFS="$WORK_DIR/rootfs"
LIVE_ROOT="$WORK_DIR/live_root"
SRC_ISO="$DOWNLOAD_DIR/$ISO_NAME"
SLUG="$(printf '%s' "$MYOS_NAME" | tr '[:upper:] ' '[:lower:]-')"
OUT_ISO="$OUTPUT_DIR/${SLUG}-${MYOS_VERSION}-amd64.iso"

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

# ==============================================================================
# 2. Host Dependency Checks (auto-installs missing build tools on Debian/Ubuntu)
# ==============================================================================
MISSING_PKGS=()
for tool in xorriso unsquashfs mksquashfs curl python3; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    case "$tool" in
      xorriso) MISSING_PKGS+=(xorriso) ;;
      unsquashfs|mksquashfs) MISSING_PKGS+=(squashfs-tools) ;;
      curl) MISSING_PKGS+=(curl) ;;
      python3) MISSING_PKGS+=(python3) ;;
    esac
  fi
done

if [ "${#MISSING_PKGS[@]}" -gt 0 ]; then
  log "Installing missing host build tools: ${MISSING_PKGS[*]}"
  apt-get update && apt-get install -y "${MISSING_PKGS[@]}"
fi

for tool in xorriso unsquashfs mksquashfs curl sha256sum md5sum chroot python3; do
  command -v "$tool" >/dev/null 2>&1 || die "Required tool '$tool' is not installed."
done

# ==============================================================================
# 3. Chroot Mount Safety & Cleanup Handlers
# ==============================================================================
unmount_chroot() {
  local m
  for m in run sys proc dev/pts dev; do
    if mountpoint -q "$ROOTFS/$m" 2>/dev/null; then
      umount -lf "$ROOTFS/$m" || true
    fi
  done
}

restore_resolv() {
  local r="$ROOTFS/etc/resolv.conf"
  if [ -e "$r.myos-orig" ] || [ -L "$r.myos-orig" ]; then
    rm -f "$r"
    mv "$r.myos-orig" "$r"
  fi
}

cleanup() {
  unmount_chroot
  restore_resolv
}
trap cleanup EXIT

if [ -d "$ROOTFS" ] && grep -q " $ROOTFS/" /proc/mounts; then
  die "Stale mounts found under $ROOTFS. Run: sudo umount -lf $ROOTFS/{run,sys,proc,dev/pts,dev}"
fi

# ==============================================================================
# 4. Download & Verify Upstream Ubuntu Base ISO
# ==============================================================================
log "1/6 Obtaining base ISO ($ISO_NAME)"
mkdir -p "$DOWNLOAD_DIR"
if [ ! -f "$SRC_ISO" ]; then
  curl -fL --retry 3 --retry-delay 5 -o "$SRC_ISO.part" "$UBUNTU_BASE_URL/$ISO_NAME"
  mv "$SRC_ISO.part" "$SRC_ISO"
else
  echo "Using cached $SRC_ISO"
fi

log "Verifying SHA256 checksum"
curl -fsSL --retry 3 -o "$DOWNLOAD_DIR/SHA256SUMS" "$UBUNTU_BASE_URL/SHA256SUMS"
EXPECTED="$(awk -v n="$ISO_NAME" '{f=$2; sub(/^\*/, "", f); if (f == n) print $1}' "$DOWNLOAD_DIR/SHA256SUMS")"
[ -n "$EXPECTED" ] || die "$ISO_NAME not found in $UBUNTU_BASE_URL/SHA256SUMS"
ACTUAL="$(sha256sum "$SRC_ISO" | awk '{print $1}')"
if [ "$EXPECTED" != "$ACTUAL" ]; then
  rm -f "$SRC_ISO"
  die "Checksum mismatch for $ISO_NAME (deleted corrupted file; re-run build)"
fi
echo "Checksum OK"

# ==============================================================================
# 5. Unpack SquashFS Root Filesystem & ISO Metadata
# ==============================================================================
log "2/6 Extracting root filesystem from base ISO"
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR" "$OUTPUT_DIR"

CASPER_LIST="$(xorriso -indev "$SRC_ISO" -ls /casper 2>/dev/null || true)"
if printf '%s\n' "$CASPER_LIST" | grep -q "'filesystem.squashfs'"; then
  ISO_LAYOUT="single"
  echo "Detected single-squashfs ISO layout"
  xorriso -osirrox on -indev "$SRC_ISO" \
    -extract /casper/filesystem.squashfs "$WORK_DIR/filesystem.squashfs" \
    -extract /md5sum.txt "$WORK_DIR/md5sum.txt" >/dev/null
  chmod u+w "$WORK_DIR/md5sum.txt"
  unsquashfs -no-progress -d "$ROOTFS" "$WORK_DIR/filesystem.squashfs"
  rm -f "$WORK_DIR/filesystem.squashfs"
elif printf '%s\n' "$CASPER_LIST" | grep -q "'minimal.squashfs'"; then
  ISO_LAYOUT="layered"
  echo "Detected Ubuntu 24.04 layered-squashfs ISO layout"
  xorriso -osirrox on -indev "$SRC_ISO" \
    -extract /casper/minimal.squashfs "$WORK_DIR/minimal.squashfs" \
    -extract /casper/minimal.standard.squashfs "$WORK_DIR/minimal.standard.squashfs" \
    -extract /casper/minimal.standard.live.squashfs "$WORK_DIR/minimal.standard.live.squashfs" \
    -extract /casper/install-sources.yaml "$WORK_DIR/install-sources.yaml" \
    -extract /md5sum.txt "$WORK_DIR/md5sum.txt" >/dev/null
  chmod u+w "$WORK_DIR/md5sum.txt" "$WORK_DIR/install-sources.yaml"
  unsquashfs -no-progress -d "$ROOTFS" "$WORK_DIR/minimal.squashfs"
  rm -f "$WORK_DIR/minimal.squashfs"
  unsquashfs -f -no-progress -d "$ROOTFS" "$WORK_DIR/minimal.standard.squashfs"
  rm -f "$WORK_DIR/minimal.standard.squashfs"
  unsquashfs -no-progress -d "$LIVE_ROOT" "$WORK_DIR/minimal.standard.live.squashfs"
  rm -f "$WORK_DIR/minimal.standard.live.squashfs"
else
  die "Unsupported /casper layout in $SRC_ISO (expected filesystem.squashfs or minimal.squashfs)"
fi

if xorriso -indev "$SRC_ISO" -find /boot/grub -name 'grub.cfg' 2>/dev/null | grep -q '/boot/grub/grub.cfg'; then
  xorriso -osirrox on -indev "$SRC_ISO" -extract /boot/grub/grub.cfg "$WORK_DIR/grub.cfg" >/dev/null
  chmod u+w "$WORK_DIR/grub.cfg"
fi

# ==============================================================================
# 6. Chroot Customization
# ==============================================================================
log "3/6 Running chroot customization (customize.sh)"
mount --bind /dev "$ROOTFS/dev"
mount --bind /dev/pts "$ROOTFS/dev/pts"
mount -t proc proc "$ROOTFS/proc"
mount -t sysfs sys "$ROOTFS/sys"
mount -t tmpfs tmpfs "$ROOTFS/run"

RESOLV="$ROOTFS/etc/resolv.conf"
if [ -e "$RESOLV" ] || [ -L "$RESOLV" ]; then mv "$RESOLV" "$RESOLV.myos-orig"; fi
if [ -r /run/systemd/resolve/resolv.conf ]; then
  cp /run/systemd/resolve/resolv.conf "$RESOLV"
else
  printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$RESOLV"
fi

STAGE="$ROOTFS/tmp/myos-build"
mkdir -p "$STAGE"
cp customize.sh orion-app.py startpage.html "$STAGE/"
cp -a assets "$STAGE/assets"
if [ -d "$ROOT_DIR/debs" ] && compgen -G "$ROOT_DIR/debs/*.deb" >/dev/null; then
  mkdir -p "$STAGE/debs"
  cp -a "$ROOT_DIR/debs/"*.deb "$STAGE/debs/"
fi

chroot "$ROOTFS" /usr/bin/env -i \
  HOME=/root \
  TERM="${TERM:-dumb}" \
  PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  MYOS_NAME="$MYOS_NAME" \
  MYOS_VERSION="$MYOS_VERSION" \
  LAB_PASSCODE="$LAB_PASSCODE" \
  /bin/bash /tmp/myos-build/customize.sh

rm -rf "$STAGE"

chroot "$ROOTFS" dpkg-query -W --showformat='${Package}\t${Version}\n' > "$WORK_DIR/filesystem.manifest"
ROOTFS_SIZE="$(du -sx --block-size=1 "$ROOTFS" | cut -f1)"
printf '%s\n' "$ROOTFS_SIZE" > "$WORK_DIR/filesystem.size"

if [ "$ISO_LAYOUT" = "layered" ]; then
  LIVE_SCHEMAS="$LIVE_ROOT/usr/share/glib-2.0/schemas"
  if [ -d "$LIVE_SCHEMAS" ]; then
    mkdir -p "$ROOTFS/tmp/live-schemas"
    cp -a "$ROOTFS/usr/share/glib-2.0/schemas/"*.xml "$ROOTFS/tmp/live-schemas/" 2>/dev/null || true
    cp -a "$ROOTFS/usr/share/glib-2.0/schemas/"*.override "$ROOTFS/tmp/live-schemas/" 2>/dev/null || true
    cp -a "$LIVE_SCHEMAS/"*.xml "$ROOTFS/tmp/live-schemas/" 2>/dev/null || true
    cp -a "$LIVE_SCHEMAS/"*.override "$ROOTFS/tmp/live-schemas/" 2>/dev/null || true
    cp -a "$ROOTFS/usr/share/glib-2.0/schemas/99_linux_orion.gschema.override" "$ROOTFS/tmp/live-schemas/" 2>/dev/null || true
    chroot "$ROOTFS" glib-compile-schemas /tmp/live-schemas
    cp -a "$ROOTFS/tmp/live-schemas/gschemas.compiled" "$LIVE_SCHEMAS/gschemas.compiled"
    cp -a "$ROOTFS/usr/share/glib-2.0/schemas/99_linux_orion.gschema.override" "$LIVE_SCHEMAS/" 2>/dev/null || true
    rm -rf "$ROOTFS/tmp/live-schemas"
  fi
  rm -f "$LIVE_ROOT/var/lib/dpkg/status" "$LIVE_ROOT/var/lib/dpkg/status-old"
  LIVE_SIZE="$(du -sx --block-size=1 "$LIVE_ROOT" | cut -f1)"
  printf '%s\n' "$LIVE_SIZE" > "$WORK_DIR/minimal.standard.live.size"
fi

unmount_chroot
restore_resolv

# ==============================================================================
# 7. Repack SquashFS, Update Checksums & Master Hybrid ISO
# ==============================================================================
log "4/6 Compressing root filesystem (${SQUASHFS_COMP})"
case "$SQUASHFS_COMP" in
  xz)   COMP_OPTS=(-comp xz -b 1M -Xdict-size 100%) ;;
  zstd) COMP_OPTS=(-comp zstd -Xcompression-level 15 -b 1M) ;;
  *)    COMP_OPTS=(-comp "$SQUASHFS_COMP") ;;
esac

if [ "$ISO_LAYOUT" = "single" ]; then
  mksquashfs "$ROOTFS" "$WORK_DIR/filesystem.new.squashfs" -noappend -no-recovery "${COMP_OPTS[@]}"
  rm -rf "$ROOTFS"
else
  mksquashfs "$ROOTFS" "$WORK_DIR/minimal.new.squashfs" -noappend -no-recovery "${COMP_OPTS[@]}"
  rm -rf "$ROOTFS"

  mksquashfs "$LIVE_ROOT" "$WORK_DIR/minimal.standard.live.new.squashfs" -noappend -no-recovery "${COMP_OPTS[@]}"
  rm -rf "$LIVE_ROOT"

  mkdir -p "$WORK_DIR/empty_layer"
  mksquashfs "$WORK_DIR/empty_layer" "$WORK_DIR/minimal.standard.new.squashfs" -noappend -no-recovery "${COMP_OPTS[@]}"
  rmdir "$WORK_DIR/empty_layer"

  {
    echo "--- /dev/null"
    echo "+++ /build/linux-orion.manifest"
    sed 's/^/+/' "$WORK_DIR/filesystem.manifest"
  } > "$WORK_DIR/minimal.manifest"
  cp "$WORK_DIR/filesystem.size" "$WORK_DIR/minimal.size"
  : > "$WORK_DIR/minimal.standard.manifest"
  printf '0\n' > "$WORK_DIR/minimal.standard.size"

  python3 - "$WORK_DIR/install-sources.yaml" "$MYOS_NAME" "$ROOTFS_SIZE" << 'PY'
import sys

path, os_name, size_str = sys.argv[1], sys.argv[2], sys.argv[3]
size_val = int(size_str)

yaml_out = f"""- default: true
  description:
    en: {os_name} Engineering & RUET CSE Edition.
  id: ubuntu-desktop
  locale_support: langpack
  name:
    en: {os_name}
  path: minimal.squashfs
  preinstalled_langs:
  - de
  - en
  - es
  - fr
  - it
  - pt
  - ru
  - zh
  - ''
  size: {size_val}
  type: fsimage-layered
  variant: desktop
  variations:
    standard:
      path: minimal.squashfs
      size: {size_val}
"""
with open(path, "w", encoding="utf-8") as fh:
    fh.write(yaml_out)
PY
fi

log "5/6 Updating ISO integrity checksums & GRUB menu"
if [ "$ISO_LAYOUT" = "single" ]; then
  NEW_SQ="$WORK_DIR/filesystem.new.squashfs"
  sed -i -E '/ \.\/casper\/filesystem\.(squashfs|manifest|size)$/d' "$WORK_DIR/md5sum.txt"
  {
    echo "$(md5sum < "$NEW_SQ" | awk '{print $1}')  ./casper/filesystem.squashfs"
    echo "$(md5sum < "$WORK_DIR/filesystem.manifest" | awk '{print $1}')  ./casper/filesystem.manifest"
    echo "$(md5sum < "$WORK_DIR/filesystem.size" | awk '{print $1}')  ./casper/filesystem.size"
  } >> "$WORK_DIR/md5sum.txt"
else
  sed -i -E '/ \.\/casper\/(filesystem\.(manifest|size)|minimal\.(squashfs|manifest|size)|minimal\.standard\.(squashfs|manifest|size)|minimal\.standard\.live\.(squashfs|size)|install-sources\.yaml)$/d' "$WORK_DIR/md5sum.txt"
  {
    echo "$(md5sum < "$WORK_DIR/minimal.new.squashfs" | awk '{print $1}')  ./casper/minimal.squashfs"
    echo "$(md5sum < "$WORK_DIR/minimal.manifest" | awk '{print $1}')  ./casper/minimal.manifest"
    echo "$(md5sum < "$WORK_DIR/minimal.size" | awk '{print $1}')  ./casper/minimal.size"
    echo "$(md5sum < "$WORK_DIR/minimal.standard.new.squashfs" | awk '{print $1}')  ./casper/minimal.standard.squashfs"
    echo "$(md5sum < "$WORK_DIR/minimal.standard.manifest" | awk '{print $1}')  ./casper/minimal.standard.manifest"
    echo "$(md5sum < "$WORK_DIR/minimal.standard.size" | awk '{print $1}')  ./casper/minimal.standard.size"
    echo "$(md5sum < "$WORK_DIR/minimal.standard.live.new.squashfs" | awk '{print $1}')  ./casper/minimal.standard.live.squashfs"
    echo "$(md5sum < "$WORK_DIR/minimal.standard.live.size" | awk '{print $1}')  ./casper/minimal.standard.live.size"
    echo "$(md5sum < "$WORK_DIR/filesystem.manifest" | awk '{print $1}')  ./casper/filesystem.manifest"
    echo "$(md5sum < "$WORK_DIR/filesystem.size" | awk '{print $1}')  ./casper/filesystem.size"
    echo "$(md5sum < "$WORK_DIR/install-sources.yaml" | awk '{print $1}')  ./casper/install-sources.yaml"
  } >> "$WORK_DIR/md5sum.txt"
fi

if [ -f "$WORK_DIR/grub.cfg" ]; then
  sed -i "s/Try or Install Ubuntu/Try or Install ${MYOS_NAME}/g; s/Ubuntu (safe graphics)/${MYOS_NAME} (safe graphics)/g" "$WORK_DIR/grub.cfg"
  sed -i -E '/ \.\/boot\/grub\/grub\.cfg$/d' "$WORK_DIR/md5sum.txt"
  echo "$(md5sum < "$WORK_DIR/grub.cfg" | awk '{print $1}')  ./boot/grub/grub.cfg" >> "$WORK_DIR/md5sum.txt"
fi

log "6/6 Mastering bootable hybrid ISO: $OUT_ISO"
VOLID="$(printf '%s %s' "$MYOS_NAME" "$MYOS_VERSION" | cut -c1-32)"
if [ "$ISO_LAYOUT" = "single" ]; then
  XORRISO_ARGS=(
    -indev "$SRC_ISO" -outdev "$OUT_ISO"
    -volid "$VOLID"
    -boot_image any replay
    -map "$WORK_DIR/filesystem.new.squashfs" /casper/filesystem.squashfs
    -map "$WORK_DIR/filesystem.manifest" /casper/filesystem.manifest
    -map "$WORK_DIR/filesystem.size" /casper/filesystem.size
    -map "$WORK_DIR/md5sum.txt" /md5sum.txt
  )
else
  XORRISO_ARGS=(
    -indev "$SRC_ISO" -outdev "$OUT_ISO"
    -volid "$VOLID"
    -boot_image any replay
    -map "$WORK_DIR/minimal.new.squashfs" /casper/minimal.squashfs
    -map "$WORK_DIR/minimal.manifest" /casper/minimal.manifest
    -map "$WORK_DIR/minimal.size" /casper/minimal.size
    -map "$WORK_DIR/minimal.standard.new.squashfs" /casper/minimal.standard.squashfs
    -map "$WORK_DIR/minimal.standard.manifest" /casper/minimal.standard.manifest
    -map "$WORK_DIR/minimal.standard.size" /casper/minimal.standard.size
    -map "$WORK_DIR/minimal.standard.live.new.squashfs" /casper/minimal.standard.live.squashfs
    -map "$WORK_DIR/minimal.standard.live.size" /casper/minimal.standard.live.size
    -map "$WORK_DIR/filesystem.manifest" /casper/filesystem.manifest
    -map "$WORK_DIR/filesystem.size" /casper/filesystem.size
    -map "$WORK_DIR/install-sources.yaml" /casper/install-sources.yaml
    -map "$WORK_DIR/md5sum.txt" /md5sum.txt
  )
fi
if [ -f "$WORK_DIR/grub.cfg" ]; then
  XORRISO_ARGS+=(-map "$WORK_DIR/grub.cfg" /boot/grub/grub.cfg)
fi
if xorriso -indev "$SRC_ISO" -find /casper -name 'filesystem.squashfs.gpg' 2>/dev/null | grep -q 'squashfs.gpg'; then
  XORRISO_ARGS+=(-rm /casper/filesystem.squashfs.gpg --)
fi

rm -f "$OUT_ISO"
xorriso "${XORRISO_ARGS[@]}" -commit

rm -rf "$WORK_DIR"
( cd "$OUTPUT_DIR" && sha256sum "$(basename "$OUT_ISO")" > "$(basename "$OUT_ISO").sha256" )

log "Done: $OUT_ISO ($(du -h "$OUT_ISO" | cut -f1))"
