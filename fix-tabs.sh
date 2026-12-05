#!/usr/bin/env bash
# convert space-separated catalog to real tabs (6 fixed fields, rest = usage)
set -euo pipefail
f="${1:-catalog/tools.tsv}"
[[ -f $f ]] || { echo "no such file: $f" >&2; exit 1; }
tmp=$(mktemp)
awk 'NR==1{print "id\tcat\tname\tmethod\ttarget\tusage"; next}
     /^#/||NF==0{print; next}
     {rest=$6; for(i=7;i<=NF;i++) rest=rest" "$i;
      printf "%s\t%s\t%s\t%s\t%s\t%s\n",$1,$2,$3,$4,$5,rest}' "$f" > "$tmp"
mv "$tmp" "$f"
echo "converted $f to tab-separated"
