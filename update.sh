#!/usr/bin/env bash
set -uo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"; source "$ROOT/lib/common.sh"
log "refreshing indexes"
$SUDO apt-get update -qq
pipx upgrade-all 2>/dev/null || true
while IFS=$'\t' read -r id _ _ method _; do
  [[ $method == git && -d $ROOT/tools/$id ]] && { git -C "$ROOT/tools/$id" pull --ff-only -q || warn "$id diverged"; }
done < <(rows)
ok "update pass complete"
