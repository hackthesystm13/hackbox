#!/usr/bin/env bash
set -uo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
source "$ROOT/lib/common.sh"
ensure_dirs
miss=0; total=0
while IFS=$'\t' read -r id cat name _; do
  ((total++))
  if have "$id"; then printf '  OK      %-22s %s\n' "$id" "$cat"
  else printf '  MISSING %-22s %s\n' "$id" "$cat"; ((miss++)); fi
done < <(rows)
echo
printf '%d / %d present, %d missing\n' "$((total-miss))" "$total" "$miss"
(( miss )) && exit 1 || exit 0
