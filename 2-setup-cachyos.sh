#!/usr/bin/env bash
# ---------------------------------------------------------------------------
#  2-setup-cachyos.sh  -  one-time setup, Linux (CachyOS) side.
#
#  What it does
#    1. Finds the "Shared" partition the Windows script created.
#    2. Mounts it at /mnt/shared automatically on every boot (adds one line
#       to /etc/fstab, with a backup of the old file).
#    3. Adds a ~/Shared link in your home folder.
#    4. Optionally mounts your Windows C: drive read-only at /mnt/windows,
#       so you can also open Windows files from Linux.
#
#  Usage
#    sudo bash 2-setup-cachyos.sh
#    sudo bash 2-setup-cachyos.sh --dry-run        # show, change nothing
#    sudo bash 2-setup-cachyos.sh --no-windows     # skip the Windows mount
# ---------------------------------------------------------------------------

set -euo pipefail

SHARE_LABEL="${SHARE_LABEL:-Shared}"
MOUNT_POINT="${MOUNT_POINT:-/mnt/shared}"
WIN_MOUNT="${WIN_MOUNT:-/mnt/windows}"
WITH_WINDOWS=1
DRY_RUN=0

for arg in "$@"; do
  case "$arg" in
    --no-windows) WITH_WINDOWS=0 ;;
    --dry-run)    DRY_RUN=1 ;;
    -h|--help)    sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg"; exit 2 ;;
  esac
done

c_ok()   { printf '   \033[32m%s\033[0m\n' "$*"; }
c_note() { printf '   \033[33m%s\033[0m\n' "$*"; }
c_step() { printf '\n== %s\n' "$*"; }
die()    { printf '\nSTOPPED: %s\n' "$*" >&2; exit 1; }

# --- make sure we are root -------------------------------------------------
if [[ $EUID -ne 0 ]]; then
  echo "Re-running with sudo..."
  exec sudo -- bash "$0" "$@"
fi

# --- who is the normal user? ----------------------------------------------
TARGET_USER="${SUDO_USER:-}"
if [[ -z "$TARGET_USER" || "$TARGET_USER" == "root" ]]; then
  TARGET_USER="$(getent passwd | awk -F: '$3>=1000 && $3<65534 {print $1; exit}')"
fi
[[ -n "$TARGET_USER" ]] || die "Could not work out which user account this is for."
TARGET_UID="$(id -u "$TARGET_USER")"
TARGET_GID="$(id -g "$TARGET_USER")"
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"

echo
echo "  Shared drive setup - Linux side"
echo "  -------------------------------"
echo "   user : $TARGET_USER (uid $TARGET_UID)"
echo "   mode : $([[ $DRY_RUN -eq 1 ]] && echo 'dry run' || echo 'live')"

# --- locate the shared partition ------------------------------------------
c_step 'Looking for the shared partition'
DEV="$(blkid -L "$SHARE_LABEL" 2>/dev/null || true)"
if [[ -z "$DEV" ]]; then
  DEV="$(lsblk -rno PATH,LABEL 2>/dev/null | awk -v L="$SHARE_LABEL" '$2==L {print $1; exit}')"
fi
if [[ -z "$DEV" ]]; then
  cat <<EOF

STOPPED: no partition labelled "$SHARE_LABEL" was found.

That partition is created by the Windows script. Order of work:
  1. Boot Windows and run 1-Setup-Windows.cmd once
  2. Shut down (not hibernate/sleep), boot CachyOS
  3. Run this script again

If you already did that, check the disk by hand with:  lsblk -f
EOF
  exit 1
fi
UUID="$(blkid -s UUID -o value "$DEV")"
FS="$(blkid -s TYPE -o value "$DEV")"
[[ -n "$UUID" ]] || die "Partition $DEV has no UUID."
c_ok "$DEV  ($FS, uuid $UUID)"

[[ "$FS" == "exfat"* ]] || c_note "Note: the partition is $FS, not exfat. Mounting it anyway."

if ! command -v fsck.exfat >/dev/null 2>&1; then
  c_note 'Tip: install "exfatprogs" (pacman -S exfatprogs) to be able to repair the drive if it is ever unplugged badly.'
fi

# --- fstab -----------------------------------------------------------------
c_step 'Adding the automatic mount (/etc/fstab)'
MOUNT_OPTS="defaults,uid=${TARGET_UID},gid=${TARGET_GID},umask=0022,noatime,nofail,x-systemd.device-timeout=10"
FSTAB_LINE="UUID=${UUID}  ${MOUNT_POINT}  ${FS}  ${MOUNT_OPTS}  0  0"

if awk -v mp="$MOUNT_POINT" '$1!~/^#/ && $2==mp {found=1} END{exit !found}' /etc/fstab; then
  c_note "An entry for $MOUNT_POINT already exists - replacing it."
fi

if [[ $DRY_RUN -eq 1 ]]; then
  echo "   would write: $FSTAB_LINE"
else
  mkdir -p "$MOUNT_POINT"
  cp /etc/fstab "/etc/fstab.backup.$(date +%Y%m%d-%H%M%S)"
  # keep only the three newest backups - re-running must not litter /etc
  ls -1t /etc/fstab.backup.* 2>/dev/null | tail -n +4 | xargs -r rm -f
  # drop any previous line for this mountpoint, then add ours
  awk -v mp="$MOUNT_POINT" 'BEGIN{OFS=" "} $1!~/^#/ && $2==mp {next} {print}' /etc/fstab > /tmp/fstab.new
  printf '%s\n' "$FSTAB_LINE" >> /tmp/fstab.new
  cat /tmp/fstab.new > /etc/fstab
  rm -f /tmp/fstab.new
  c_ok 'fstab updated (old copy saved next to it)'
fi

# --- optional: Windows drive, read-only ------------------------------------
if [[ $WITH_WINDOWS -eq 1 ]]; then
  c_step 'Looking for your Windows drive'
  WIN_DEV="$(lsblk -rno PATH,FSTYPE,SIZE | awk '$2=="ntfs"{print $1" "$3}' | sort -k2 -h | tail -1 | cut -d' ' -f1)"
  if [[ -n "${WIN_DEV:-}" ]]; then
    WIN_UUID="$(blkid -s UUID -o value "$WIN_DEV")"
    WIN_LINE="UUID=${WIN_UUID}  ${WIN_MOUNT}  ntfs3  ro,uid=${TARGET_UID},gid=${TARGET_GID},umask=0022,noatime,nofail,x-systemd.device-timeout=10  0  0"
    c_ok "Windows partition: $WIN_DEV (mounted read-only)"
    if [[ $DRY_RUN -eq 1 ]]; then
      echo "   would write: $WIN_LINE"
    else
      mkdir -p "$WIN_MOUNT"
      awk -v mp="$WIN_MOUNT" '$1!~/^#/ && $2==mp {next} {print}' /etc/fstab > /tmp/fstab.new
      printf '%s\n' "$WIN_LINE" >> /tmp/fstab.new
      cat /tmp/fstab.new > /etc/fstab
      rm -f /tmp/fstab.new
    fi
    WIN_OK=1
  else
    c_note 'No NTFS partition found - skipping.'
    WIN_OK=0
  fi
else
  WIN_OK=0
fi

# --- activate --------------------------------------------------------------
if [[ $DRY_RUN -eq 1 ]]; then
  c_step 'Dry run finished - nothing was changed.'
  exit 0
fi

c_step 'Mounting now'
modprobe exfat 2>/dev/null || true
systemctl daemon-reload || true
if findmnt -M "$MOUNT_POINT" >/dev/null 2>&1; then
  umount "$MOUNT_POINT" 2>/dev/null || umount -l "$MOUNT_POINT" 2>/dev/null || true
fi
if mount "$MOUNT_POINT"; then
  c_ok "$MOUNT_POINT is mounted"
else
  die "Could not mount $MOUNT_POINT. Check 'dmesg | tail -20'."
fi

if [[ ${WIN_OK:-0} -eq 1 ]]; then
  if mount "$WIN_MOUNT" 2>/dev/null; then
    c_ok "$WIN_MOUNT is mounted (read-only)"
  else
    c_note "$WIN_MOUNT did not mount - normal if Windows is encrypted (BitLocker) or was not shut down fully."
  fi
fi

# --- home link + write test ------------------------------------------------
c_step 'Finishing touches'
if [[ -n "$TARGET_HOME" && -d "$TARGET_HOME" ]]; then
  if ln -sfnT "$MOUNT_POINT" "$TARGET_HOME/Shared" 2>/dev/null; then
    chown -h "$TARGET_USER":"$TARGET_GID" "$TARGET_HOME/Shared"
    c_ok "Link created: $TARGET_HOME/Shared"
  else
    c_note "$TARGET_HOME/Shared already exists as a real folder - left it alone. Use $MOUNT_POINT instead."
  fi
fi

if touch "$MOUNT_POINT/.write-test" 2>/dev/null; then
  rm -f "$MOUNT_POINT/.write-test"
  c_ok 'Write test passed - you can save files here.'
else
  c_note 'Write test FAILED - the drive is mounted read-only.'
fi

echo
echo '== Done'
echo "   On Linux  : ~/Shared  (same as $MOUNT_POINT)"
echo "   On Windows: the \"$SHARE_LABEL\" drive (usually S:)"
if [[ ${WIN_OK:-0} -eq 1 ]]; then
  echo "   Windows files: readable, read-only, at $WIN_MOUNT"
else
  echo "   Windows files: not mounted here."
fi
echo
echo '   Both come back automatically after every reboot.'
