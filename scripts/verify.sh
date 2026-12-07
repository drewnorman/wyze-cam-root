#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname "$0")/common.sh"

[[ $# == 2 ]] || die 'Usage: just verify MODEL /dev/disk/by-id/usb-…'
load_model "$1"
check_image
disk=$(check_disk "$2")
show_disk "$disk"
cmp -n "$IMAGE_BYTES" "$IMAGE" "$disk" || die "Read-back comparison failed for $MODEL."
printf 'Verified %s %s installer bytes on %s.\n' "$IMAGE_BYTES" "$MODEL" "$disk"
