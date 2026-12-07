#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly PROJECT_DIR

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

load_model() {
  local requested_model=$1 model hardware commit zip_path zip_hash member bytes image_hash
  {
    read -r # Skip the header.
    while IFS=$'\t' read -r model hardware commit zip_path zip_hash member bytes image_hash; do
      [[ "$model" == "$requested_model" ]] || continue
      readonly MODEL="$model" MODEL_HARDWARE="$hardware"
      readonly ZIP_SHA256="$zip_hash" IMAGE_SHA256="$image_hash"
      readonly IMAGE_MEMBER="$member" IMAGE_BYTES="$bytes"
      readonly CACHE_DIR="$PROJECT_DIR/downloads/$model/$commit"
      readonly ZIP_URL="https://raw.githubusercontent.com/wltechblog/thingino-installers/$commit/$zip_path"
      readonly ZIP="$CACHE_DIR/${zip_path##*/}" IMAGE="$CACHE_DIR/${member##*/}"
      return
    done
  } < "$PROJECT_DIR/models.tsv"
  die "Unknown camera model '$requested_model'. Run just models."
}

matches_hash() {
  local checksum
  checksum=$(sha256sum < "$2") || return
  [[ "${checksum%% *}" == "$1" ]]
}

check_zip() {
  local archive=$1
  matches_hash "$ZIP_SHA256" "$archive" || die 'ZIP hash mismatch.'
  unzip -tq "$archive" >/dev/null || die 'ZIP integrity check failed.'
  [[ "$(unzip -Z1 "$archive")" == "$IMAGE_MEMBER" ]] || die 'Unexpected ZIP contents.'
}

check_image_file() {
  local image=$1
  [[ "$(stat -c %s "$image")" == "$IMAGE_BYTES" ]] || die 'Image size mismatch.'
  matches_hash "$IMAGE_SHA256" "$image" || die 'Image hash mismatch.'
}

check_image() {
  [[ -f "$ZIP" && -f "$IMAGE" ]] || die "Run just fetch $MODEL first."
  check_zip "$ZIP"
  check_image_file "$IMAGE"
}

# Resolve the caller's path each time; do not retain a /dev/sdX name across operations.
check_disk() {
  local requested=$1 resolved type rm transport size name rootsource rootdisk mountpoints
  [[ "$requested" == /dev/* ]] || die 'Pass an explicit whole-disk path under /dev.'
  resolved=$(readlink -f -- "$requested")
  [[ -b "$resolved" ]] || die "Not a block device: $requested"
  type=$(lsblk -dnro TYPE -- "$resolved")
  [[ "$type" == disk ]] || die "Refusing a $type; pass the whole disk."
  rm=$(lsblk -dnro RM -- "$resolved")
  transport=$(lsblk -dnro TRAN -- "$resolved")
  [[ "$rm" == 1 && "$transport" == usb ]] || die 'Disk must be removable and connected over USB.'
  name=$(basename "$resolved")
  [[ -e "/sys/class/block/$name" ]] || die 'Disk disappeared.'
  size=$(lsblk -dnbo SIZE -- "$resolved")
  (( size >= IMAGE_BYTES )) || die "Image ($IMAGE_BYTES bytes) exceeds disk ($size bytes)."
  rootsource=$(findmnt -nro SOURCE /)
  rootdisk=$(lsblk -no PKNAME "${rootsource%%\[*}" 2>/dev/null || true)
  [[ -z "$rootdisk" || "$name" != "$rootdisk" ]] || die 'Refusing the system disk.'
  mountpoints=$(lsblk -nro MOUNTPOINTS -- "$resolved") || die 'Cannot inspect disk mounts.'
  if grep -Eq '^(/|/boot|/home)(/|$)' <<< "$mountpoints"; then
    die 'Refusing a disk containing a system mount.'
  fi
  printf '%s\n' "$resolved"
}

disk_identity() {
  local disk=$1 attributes device diskseq= sysfs="/sys/class/block/${1##*/}"
  attributes=$(lsblk -dnbr -o MAJ:MIN,SIZE,MODEL,SERIAL -- "$disk") || return
  device=$(readlink -e -- "$sysfs/device") || return
  if [[ -e "$sysfs/diskseq" ]]; then
    read -r diskseq < "$sysfs/diskseq" || return
  fi
  printf '%s\n%s\n%s\n' "$attributes" "$device" "$diskseq"
}

check_same_disk() {
  local requested=$1 disk=$2 expected_identity=$3 current current_identity
  current=$(check_disk "$requested") || return
  current_identity=$(disk_identity "$current") || die 'Cannot read disk identity.'
  [[ "$current" == "$disk" && "$current_identity" == "$expected_identity" ]] || die 'Disk identity changed; start again.'
}

show_disk() {
  lsblk -b -o NAME,PATH,SIZE,TYPE,RM,TRAN,MODEL,SERIAL,MOUNTPOINTS -- "$1"
}
