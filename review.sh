#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")"
command -v shellcheck >/dev/null || { echo "apt install shellcheck"; exit 1; }
rc=0
for f in install.sh hackbox.sh update.sh uninstall.sh verify.sh fix-tabs.sh lib/common.sh; do
  [[ -f $f ]] || continue
  shellcheck -S warning -x "$f" || rc=1
done
echo "--- catalog integrity ---"
awk -F'\t' 'NR>1&&$0!~/^#/{if(NF!=6)print "BAD FIELD COUNT ("NF"): "$1}' catalog/tools.tsv
awk -F'\t' 'NR>1&&$0!~/^#/{print $1}' catalog/tools.tsv | sort | uniq -d | sed 's/^/DUP ID: /'
awk -F'\t' 'NR>1&&$0!~/^#/{if($4!~/^(apt|pipx|go|cargo|gem|git|bin|deb|docker|manual)$/)print "BAD METHOD: "$1" -> "$4}' catalog/tools.tsv
echo "done"
exit $rc
