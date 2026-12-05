#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

# 1. dry-run must not mark tools as installed
sed -i 's|^  mark "\$id"$|  (( DRY_RUN )) \|\| mark "$id"|' install.sh

# 2. retry mode must skip the interactive menu
sed -i 's|if \[\[ -z "\$ONLY" && \${#SEL\[@\]} -eq 0 && \$DO_ALL -eq 0 \]\]; then|if [[ -z "$ONLY" \&\& ${#SEL[@]} -eq 0 \&\& $DO_ALL -eq 0 \&\& ${RETRY_FAILED:-0} -eq 0 ]]; then|' install.sh

# 3. add deb method (with 404 resolver) before manual)
python3 - <<'PY'
s = open('install.sh').read()
deb = '''    deb)    local dtmp="$TOOLS_DIR/.dl-$id" durl="$target"
            if [[ $durl == *github.com/*/releases/* ]]; then
              local drepo dwant
              drepo=$(sed -E 's#.*github\\.com/([^/]+/[^/]+)/releases.*#\\1#' <<<"$durl")
              dwant=$(basename "${durl%%\\?*}")
              if ! run "curl -fsSL '$durl' -o '$dtmp'" 2>/dev/null; then
                warn "$name: asset 404, resolving via API"
                durl=$(gh_resolve "$drepo" "$dwant") || { warn "$name: resolve failed"; mark_fail "$id"; return 1; }
                run "curl -fsSL '$durl' -o '$dtmp'" || { warn "$name: download failed"; mark_fail "$id"; return 1; }
              fi
            else
              run "curl -fsSL '$durl' -o '$dtmp'" || { warn "$name: download failed"; mark_fail "$id"; return 1; }
            fi
            run "$SUDO apt-get install -y -qq '$dtmp'" || { warn "$name: deb install failed"; mark_fail "$id"; return 1; }
            run "rm -f '$dtmp'" ;;
'''
old = "    manual) warn \"$name manual: $target\" ;;"
assert old in s, "manual case not found"
s = s.replace(old, deb + old)
open('install.sh','w').write(s)
PY

# 4. retry block: exit properly, report failures, stop the main loop running
python3 - <<'PY'
import re
s = open('install.sh').read()
new = '''
if [[ ${RETRY_FAILED:-0} == 1 ]]; then
  ensure_dirs
  if [[ ! -f $STATE/failed ]]; then ok "nothing to retry"; exit 0; fi
  mapfile -t FIDS < <(sort -u "$STATE/failed")
  : > "$STATE/failed"
  for f in "${FIDS[@]}"; do
    row=$(awk -F'\\t' -v i="$f" '$1==i' "$CATALOG")
    [[ -z $row ]] && continue
    IFS=$'\\t' read -r id c name method target _ <<<"$row"
    install_one "$id" "$c" "$name" "$method" "$target"
  done
  if [[ -s $STATE/failed ]]; then
    echo; warn "still failing:"; sort -u "$STATE/failed" | sed 's/^/    /'; exit 1
  fi
  ok "retry complete"; exit 0
fi
'''
s = re.sub(r"\nif \[\[ \$\{RETRY_FAILED:-0\} == 1 \]\]; then.*\Z", new, s, flags=re.S)
open('install.sh','w').write(s)
PY

# 5. osquery -> official release deb
sed -i 's|^osquery .*|osquery blue osquery deb https://github.com/osquery/osquery/releases/latest/download/osquery_5.19.0.linux_amd64.deb osqueryi # official deb, version in filename|' catalog/tools.tsv

# 6. clear the ledger the dry-run polluted
rm -f .state/installed .state/failed

bash -n install.sh && bash -n lib/common.sh && echo "syntax OK"
