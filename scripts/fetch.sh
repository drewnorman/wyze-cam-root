#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/common.sh
source "$(dirname "$0")/common.sh"

[[ $# == 1 ]] || die 'Usage: just fetch MODEL'
load_model "$1"

mkdir -p -- "$CACHE_DIR"
staging=$(mktemp -d "$CACHE_DIR/.fetch.XXXXXXXX")
trap 'rm -rf -- "$staging"' EXIT

archive=$ZIP
if [[ ! -f "$ZIP" ]] || ! matches_hash "$ZIP_SHA256" "$ZIP"; then
  archive="$staging/${ZIP##*/}"
  curl --fail --location --retry 3 --output "$archive" "$ZIP_URL"
fi
check_zip "$archive"
unzip -p "$archive" "$IMAGE_MEMBER" > "$staging/image"
check_image_file "$staging/image"

if [[ "$archive" != "$ZIP" ]]; then
  mv -fT -- "$archive" "$ZIP"
fi
mv -fT -- "$staging/image" "$IMAGE"

printf 'Validated image for %s:\n%s  %s\n' "$MODEL_HARDWARE" "$IMAGE_SHA256" "$IMAGE"
fdisk -l "$IMAGE"
