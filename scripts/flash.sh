#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname "$0")/common.sh"

[[ $# == 2 ]] || die 'Usage: just flash MODEL /dev/disk/by-id/usb-…'
load_model "$1"
check_image
requested=$2
disk=$(check_disk "$requested")
(( EUID == 0 )) || die "Run this command as root: sudo just flash $MODEL /dev/disk/by-id/usb-…"
command -v python3 >/dev/null || die 'Python 3 is required to flash the card.'
identity=$(disk_identity "$disk") || die 'Cannot read disk identity.'
read -r device_number _ <<< "$identity"
disk_sequence=${identity##*$'\n'}
[[ "$disk_sequence" =~ ^[0-9]+$ ]] || die 'Cannot read Linux disk sequence; refusing to flash.'
printf 'Camera: %s (%s)\nInstaller: %s (%s bytes)\nTarget: %s\n' \
  "$MODEL_HARDWARE" "$MODEL" "$IMAGE" "$IMAGE_BYTES" "$disk"
show_disk "$disk"
printf 'Disk identity: %s\n' "$identity"
printf 'Type ERASE %s to erase this entire disk: ' "$disk"
if ! IFS= read -r confirmation || [[ "$confirmation" != "ERASE $disk" ]]; then
  die 'Erase confirmation did not match.'
fi
check_same_disk "$requested" "$disk" "$identity"

# Unmount all target partitions, including any mounted below nested paths.
while IFS= read -r part; do
  while IFS= read -r mountpoint; do
    [[ -z "$mountpoint" ]] && continue
    printf 'Unmounting %s (%s)\n' "$part" "$mountpoint"
    umount -- "$mountpoint"
  done < <(findmnt -nro TARGET -S "$part" || true)
done < <(lsblk -nrpo NAME,TYPE -- "$disk" | awk '$2 == "part" { print $1 }')

# Refuse the write if the disk changed or a filesystem is still mounted.
check_same_disk "$requested" "$disk" "$identity"
mountpoints=$(lsblk -nro MOUNTPOINTS -- "$disk") || die 'Cannot inspect disk mounts.'
if grep -q '[^[:space:]]' <<< "$mountpoints"; then
  die 'Target still has mounted filesystems.'
fi
python3 "$PROJECT_DIR/scripts/write_image.py" "$disk" "$device_number" "$disk_sequence" "$IMAGE" "$IMAGE_BYTES"
show_disk "$disk"
printf 'Verified %s %s installer bytes on %s.\n' "$IMAGE_BYTES" "$MODEL" "$disk"
