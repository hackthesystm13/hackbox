#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

# 1. resolver in common.sh
cat >> lib/common.sh <<'EOF'

mark_fail() { echo "$1" >> "$STATE/failed"; }

gh_resolve() {
  # $1 = owner/repo, $2 = preferred asset name
  local repo="$1" want="${2:-}" json u
  json=$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" 2>/dev/null) || return 1
  if [[ -n $want ]]; then
    u=$(jq -r --arg w "$want" '.assets[]|select(.name==$w)|.browser_download_url' <<<"$json" | head -1)
    [[ -n $u && $u != null ]] && { echo "$u"; return 0; }
  fi
  u=$(jq -r '.assets[].browser_download_url' <<<"$json" | grep -Ei 'linux|amd64|x64|all_platforms' | head -1)
  [[ -n $u ]] && { echo "$u"; return 0; }
  u=$(jq -r '.assets[].browser_download_url' <<<"$json" | grep -Ei '\.zip$' | head -1)
  [[ -n $u ]] && { echo "$u"; return 0; }
  jq -r '.assets[0].browser_download_url' <<<"$json" | grep -v null
}
EOF

# 2. new bin block
cat > /tmp/binblock.txt <<'EOF'
    bin)    local tmp="$TOOLS_DIR/.dl-$id" url="$target"
            if [[ $url == *github.com/*/releases/* ]]; then
              local repo want
              repo=$(sed -E 's#.*github\.com/([^/]+/[^/]+)/releases.*#\1#' <<<"$url")
              want=$(basename "${url%%\?*}")
              if ! run "curl -fsSL '$url' -o '$tmp'" 2>/dev/null; then
                warn "$name: asset 404, resolving via API"
                url=$(gh_resolve "$repo" "$want") || { warn "$name: resolve failed"; mark_fail "$id"; return 1; }
                run "curl -fsSL '$url' -o '$tmp'" || { warn "$name: download failed"; mark_fail "$id"; return 1; }
              fi
            else
              run "curl -fsSL '$url' -o '$tmp'" || { warn "$name: download failed"; mark_fail "$id"; return 1; }
            fi
            if [[ $url == *.zip || $url == *.tar.gz ]]; then
              run "mkdir -p '$TOOLS_DIR/$id'"
              if [[ $url == *.zip ]]; then run "unzip -oq '$tmp' -d '$TOOLS_DIR/$id'"
              else run "tar -xzf '$tmp' -C '$TOOLS_DIR/$id'"; fi
              run "chmod +x '$TOOLS_DIR/$id'/* 2>/dev/null || true"
              run "ln -sf \"\$(find '$TOOLS_DIR/$id' -type f -perm -u+x | head -1)\" '$BIN_DIR/$id' 2>/dev/null || true"
            else
              run "install -m 755 '$tmp' '$BIN_DIR/$id'"
            fi
            run "rm -f '$tmp'" ;;
EOF

python3 - <<'PY'
import re
s = open('install.sh').read()
new = open('/tmp/binblock.txt').read()
s2, n = re.subn(r"    bin\).*?run \"rm -f '\$tmp'\" ;;\n", lambda m: new, s, flags=re.S)
assert n == 1, f"bin block not matched ({n})"
open('install.sh','w').write(s2)
PY

# 3. failure tracking on remaining methods
sed -i 's/warn "\$name: apt failed"; return 1;/warn "$name: apt failed"; mark_fail "$id"; return 1;/' install.sh
sed -i 's/warn "\$name: pipx failed"; return 1;/warn "$name: pipx failed"; mark_fail "$id"; return 1;/' install.sh
sed -i 's/warn "\$name: go failed"; return 1;/warn "$name: go failed"; mark_fail "$id"; return 1;/' install.sh
sed -i 's/warn "\$name: clone failed"; return 1;/warn "$name: clone failed"; mark_fail "$id"; return 1;/' install.sh
sed -i 's/warn "\$name: pull failed"; return 1;/warn "$name: pull failed"; mark_fail "$id"; return 1;/' install.sh

# 4. --retry-failed flag
sed -i 's|    --only)    ONLY="\$2"; shift ;;|    --only)    ONLY="$2"; shift ;;\n    --retry-failed) RETRY_FAILED=1 ;;|' install.sh
sed -i 's|^SEL=(); ONLY=""; DO_ALL=0|SEL=(); ONLY=""; DO_ALL=0; RETRY_FAILED=0|' install.sh

cat >> install.sh <<'EOF'

if [[ ${RETRY_FAILED:-0} == 1 ]]; then
  [[ -f $STATE/failed ]] || { ok "nothing to retry"; exit 0; }
  mapfile -t FIDS < <(sort -u "$STATE/failed")
  : > "$STATE/failed"
  for f in "${FIDS[@]}"; do
    row=$(awk -F'\t' -v i="$f" '$1==i' "$CATALOG")
    [[ -z $row ]] && continue
    IFS=$'\t' read -r id c name method target _ <<<"$row"
    install_one "$id" "$c" "$name" "$method" "$target"
  done
fi

if [[ -s ${STATE:-/nonexistent}/failed ]]; then
  echo; warn "still failing:"; sort -u "$STATE/failed" | sed 's/^/    /'
  warn "rerun: ./install.sh --retry-failed"
fi
EOF

# 5. SharpHound row -> resolver-friendly, note windows-only
sed -i 's|^sharphound .*|sharphound ad SharpHound bin https://github.com/SpecterOps/SharpHound/releases/latest/download/SharpHound.zip SharpHound.exe -c All # windows binary, copy to target|' catalog/tools.tsv

bash -n install.sh && bash -n lib/common.sh && echo "syntax OK"
