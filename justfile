set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments

default:
    @just --list

devices:
    @lsblk -b -o NAME,PATH,SIZE,TYPE,RM,TRAN,MODEL,SERIAL,MOUNTPOINTS

models:
    @cut -f 1,2 models.tsv

fetch model:
    @bash scripts/fetch.sh "$@"

flash model disk:
    @bash scripts/flash.sh "$@"

verify model disk:
    @bash scripts/verify.sh "$@"

backup camera_id source:
    @bash scripts/backup.sh "$@"

check:
    @shellcheck -x -P . scripts/{backup,fetch,flash,verify}.sh
    @for script in scripts/*.sh; do bash -n "$script"; done
    @python3 -B -m unittest discover -s tests
