#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

python3 - <<'PY'
import re, sys

# ---------- 1. have() honours a binary-name map ----------
common = open('lib/common.sh').read()
old_have = 'have() { command -v "$1" >/dev/null 2>&1 || [[ -x "$BIN_DIR/$1" ]]; }'
assert old_have in common, "have() anchor missing"
new_have = '''have() {
  local id="$1" b=""
  b=$(awk -F'\\t' -v i="$id" '$1==i{print $2}' "$ROOT/catalog/binmap.tsv" 2>/dev/null)
  if [[ -n $b ]]; then
    if [[ $b == /* ]]; then [[ -e $b ]] && return 0 || return 1; fi
    command -v "$b" >/dev/null 2>&1 && return 0
    [[ -x "$BIN_DIR/$b" ]] && return 0
    return 1
  fi
  command -v "$id" >/dev/null 2>&1 || [[ -x "$BIN_DIR/$id" ]]
}'''
common = common.replace(old_have, new_have)
open('lib/common.sh','w').write(common)

# ---------- 2. replace bin + deb blocks ----------
inst = open('install.sh').read()
start = inst.index('    bin)')
end   = inst.index('    manual)')

block = '''    bin)    local tmp="$TOOLS_DIR/.dl-$id" url="$target"
            if [[ $url == *github.com/*/releases/* ]]; then
              local repo want
              repo=$(sed -E 's#.*github\\.com/([^/]+/[^/]+)/releases.*#\\1#' <<<"$url")
              want=$(basename "${url%%\\?*}")
              if ! run "curl -fsSL '$url' -o '$tmp'" 2>/dev/null; then
                warn "$name: asset 404, resolving via API"
                url=$(gh_resolve "$repo" "$want") || { warn "$name: resolve failed"; mark_fail "$id"; return 1; }
                run "curl -fsSL '$url' -o '$tmp'" || { warn "$name: download failed"; mark_fail "$id"; return 1; }
              fi
            else
              run "curl -fsSL '$url' -o '$tmp'" || { warn "$name: download failed"; mark_fail "$id"; return 1; }
            fi
            if [[ $url == *.zip || $url == *.tar.gz || $url == *.tgz ]]; then
              local dest="$TOOLS_DIR/$id"; run "mkdir -p '$dest'"
              if [[ $url == *.zip ]]; then run "unzip -oq '$tmp' -d '$dest'"
              else run "tar -xzf '$tmp' -C '$dest'"; fi
              run "chmod -R u+x '$dest' 2>/dev/null || true"
              local exe; exe=$(find "$dest" -type f -perm -u+x | head -1)
              [[ -z $exe ]] && exe=$(find "$dest" -type f | head -1)
              if [[ -n $exe ]]; then run "ln -sf '$exe' '$BIN_DIR/$id'"
              else warn "$name: archive had no files"; mark_fail "$id"; return 1; fi
            else
              run "install -m 755 '$tmp' '$BIN_DIR/$id'"
            fi
            run "rm -f '$tmp'" ;;
    deb)    local dtmp="$TOOLS_DIR/.dl-$id" durl="$target"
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
inst = inst[:start] + block + inst[end:]

# ---------- 3. suppress the premature "done" line ----------
inst = inst.replace(
  'echo; ok "done. launch: $ROOT/hackbox.sh"',
  '[[ ${RETRY_FAILED:-0} != 1 ]] && { echo; ok "done. launch: $ROOT/hackbox.sh"; }')

# ---------- 4. --verify flag ----------
inst = inst.replace('    --retry-failed) RETRY_FAILED=1 ;;',
                    '    --retry-failed) RETRY_FAILED=1 ;;\n    --verify) VERIFY=1 ;;')
inst = inst.replace('SEL=(); ONLY=""; DO_ALL=0; RETRY_FAILED=0',
                    'SEL=(); ONLY=""; DO_ALL=0; RETRY_FAILED=0; VERIFY=0')
inst = inst.replace('ensure_dirs\nOS="$(detect_os)"',
                    'ensure_dirs\n[[ ${VERIFY:-0} == 1 ]] && exec "$ROOT/verify.sh"\nOS="$(detect_os)"')
open('install.sh','w').write(inst)

# ---------- 5. catalog rows, matched by id not by space ----------
cat = open('catalog/tools.tsv').read().splitlines()
out = []
for line in cat:
    f = line.split('\t')
    if len(f) >= 6 and f[0] == 'certipy':
        out.append('certipy\tad\tCertipy\tpipx\tcertipy-ad\tcertipy find -u user@dom -p pass -dc-ip {target} # package renamed certipy-ad')
    elif len(f) >= 6 and f[0] == 'osquery':
        out.append('osquery\tblue\tosquery\tdeb\thttps://github.com/osquery/osquery/releases/latest/download/osquery_5.19.0.linux_amd64.deb\tosqueryi # official deb; resolver handles renames')
    elif len(f) >= 6 and f[0] == 'sharphound':
        out.append('sharphound\tad\tSharpHound\tbin\thttps://github.com/SpecterOps/SharpHound/releases/latest/download/SharpHound.zip\tSharpHound.exe -c All # windows binary; copy to target')
    else:
        out.append(line)
open('catalog/tools.tsv','w').write('\n'.join(out) + '\n')

# ---------- 6. binmap ----------
open('catalog/binmap.tsv','w').write('''id\tbinary
httpx\thttpx-toolkit
certipy\tcertipy
interactsh\tinteractsh-client
burpsuite\tburpsuite
zaproxy\tzaproxy
metasploit\tmsfconsole
msfvenom\tmsfvenom
bloodhound\tbloodhound-python
impacket\timpacket-secretsdump
seclists\t/usr/share/seclists
hashid\thashid
ldapdomaindump\tldapdomaindump
sharphound\t/usr/share/hackbox-sharphound
''')
print("edits applied")
PY

# ---------- 7. verify.sh ----------
cat > verify.sh <<'EOF'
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
EOF
chmod +x verify.sh

# ---------- 8. local review gate ----------
cat > review.sh <<'EOF'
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
EOF
chmod +x review.sh

# ---------- 9. CodeRabbit config ----------
cat > .coderabbit.yaml <<'EOF'
language: en-GB
early_access: false
reviews:
  profile: assertive
  high_level_summary: true
  poem: false
  review_status: true
  collapse_walkthrough: false
  path_filters:
    - "!tools/**"
    - "!bin/**"
    - "!docs/**"
  path_instructions:
    - path: "install.sh"
      instructions: |
        Prioritise: unquoted expansions, exit-status handling, dry-run safety,
        idempotency, and anything that can half-install a tool or leave a temp file.
    - path: "lib/common.sh"
      instructions: |
        Shared helpers. Check strict-mode compatibility and eval injection in run().
    - path: "catalog/tools.tsv"
      instructions: |
        Tab-separated, exactly 6 fields: id, cat, name, method, target, usage.
        Flag wrong field counts, duplicate ids, invalid methods, dead URLs,
        and package names that do not exist in Kali/Debian.
  tools:
    shellcheck:
      enabled: true
    hadolint:
      enabled: true
  auto_review:
    enabled: true
    drafts: false
    base_branches:
      - main
chat:
  auto_reply: true
EOF

bash -n install.sh && bash -n lib/common.sh && bash -n verify.sh && bash -n review.sh && echo "syntax OK"
