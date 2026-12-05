#!/usr/bin/env bash
# ./install.sh --list | --search KW | --dry-run web ad | --yes all | --only subfinder
set -uo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
source "$ROOT/lib/common.sh"

SEL=(); ONLY=""; DO_ALL=0; RETRY_FAILED=0; VERIFY=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --yes|-y)  ASSUME_YES=1 ;;
    --list)    awk -F'\t' 'NR>1&&$0!~/^#/{printf "%-24s %-12s %s\n",$1,$2,$3}' "$CATALOG"; exit 0 ;;
    --search)  awk -F'\t' -v q="$2" 'NR>1&&tolower($0)~tolower(q){printf "%-24s %-12s %s\n",$1,$2,$3}' "$CATALOG"; exit 0 ;;
    --only)    ONLY="$2"; shift ;;
    --retry-failed) RETRY_FAILED=1 ;;
    --verify) VERIFY=1 ;;
    all)       DO_ALL=1 ;;
    -h|--help) sed -n '2,3p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)        die "unknown flag $1" ;;
    *)         SEL+=("$1") ;;
  esac
  shift
done

ensure_dirs
[[ ${VERIFY:-0} == 1 ]] && exec "$ROOT/verify.sh"
OS="$(detect_os)"
case "$OS" in debian|kali|ubuntu|parrot|mint) : ;; *) warn "OS '$OS' untested" ;; esac

if [[ -z "$ONLY" && ${#SEL[@]} -eq 0 && $DO_ALL -eq 0 && ${RETRY_FAILED:-0} -eq 0 ]]; then
  mapfile -t CATS < <(categories)
  echo "Categories:"; for i in "${!CATS[@]}"; do printf '  %2d) %s\n' "$((i+1))" "${CATS[$i]}"; done
  read -rp "numbers (space sep, a = all): " pick
  [[ $pick == a ]] && DO_ALL=1 || for p in $pick; do SEL+=("${CATS[$((p-1))]}"); done
fi

install_one() {
  local id="$1" cat="$2" name="$3" method="$4" target="$5"
  name="${name//_/ }"
  if have "$id" || is_marked "$id"; then ok "$name present"; return 0; fi
  log "$name ($cat)"
  case "$method" in
    apt)    run "$SUDO apt-get install -y -qq $target" || { warn "$name: apt failed"; mark_fail "$id"; return 1; } ;;
    pipx)   run "pipx install $target --force" || { warn "$name: pipx failed"; mark_fail "$id"; return 1; } ;;
    go)     run "GOBIN='$BIN_DIR' go install $target@latest" || { warn "$name: go failed"; mark_fail "$id"; return 1; } ;;
    cargo)  run "cargo install --root '$TOOLS_DIR/$id' $target" || { warn "$name: cargo failed"; return 1; } ;;
    gem)    run "gem install --user-install $target" || { warn "$name: gem failed"; return 1; } ;;
    git)    run "git clone --depth 1 https://${target#https://} '$TOOLS_DIR/$id'" || { warn "$name: clone failed"; mark_fail "$id"; return 1; } ;;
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
              drepo=$(sed -E 's#.*github\.com/([^/]+/[^/]+)/releases.*#\1#' <<<"$durl")
              dwant=$(basename "${durl%%\?*}")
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
    manual) warn "$name manual: $target" ;;
  esac
  (( DRY_RUN )) || mark "$id"
}

if [[ -n "$ONLY" ]]; then
  row=$(awk -F'\t' -v i="$ONLY" '$1==i' "$CATALOG")
  [[ -n $row ]] || die "no tool '$ONLY'"
  cat=$(cut -f2 <<<"$row")
  pkgs=$(deps_for "$cat"); [[ -n $pkgs ]] && run "$SUDO apt-get update -qq && $SUDO apt-get install -y -qq $pkgs"
  IFS=$'\t' read -r id c name method target _ <<<"$row"
  install_one "$id" "$c" "$name" "$method" "$target"
else
  for c in $( ((DO_ALL)) && categories || printf '%s\n' "${SEL[@]}" ); do
    log "== $c =="
    pkgs=$(deps_for "$c"); [[ -n $pkgs ]] && run "$SUDO apt-get update -qq && $SUDO apt-get install -y -qq $pkgs"
    while IFS=$'\t' read -r id _ name method target _; do
      install_one "$id" "$c" "$name" "$method" "$target"
    done < <(rows "$c")
  done
fi

RC="$HOME/.bashrc"
grep -q "hackbox/bin" "$RC" 2>/dev/null || { printf '\nexport PATH="%s:$PATH"\n' "$BIN_DIR" >> "$RC"; ok "PATH updated (source ~/.bashrc)"; }
[[ ${RETRY_FAILED:-0} != 1 ]] && { echo; ok "done. launch: $ROOT/hackbox.sh"; }

if [[ ${RETRY_FAILED:-0} == 1 ]]; then
  ensure_dirs
  if [[ ! -f $STATE/failed ]]; then ok "nothing to retry"; exit 0; fi
  mapfile -t FIDS < <(sort -u "$STATE/failed")
  : > "$STATE/failed"
  for f in "${FIDS[@]}"; do
    row=$(awk -F'	' -v i="$f" '$1==i' "$CATALOG")
    [[ -z $row ]] && continue
    IFS=$'	' read -r id c name method target _ <<<"$row"
    install_one "$id" "$c" "$name" "$method" "$target"
  done
  if [[ -s $STATE/failed ]]; then
    echo; warn "still failing:"; sort -u "$STATE/failed" | sed 's/^/    /'; exit 1
  fi
  ok "retry complete"; exit 0
fi
