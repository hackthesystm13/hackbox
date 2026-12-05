#!/usr/bin/env bash
set -uo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
source "$ROOT/lib/common.sh"
ensure_dirs

entry() {
  local id="$1" cat name method target usage note full
  IFS=$'\t' read -r id cat name method target full < <(awk -F'\t' -v i="$id" '$1==i' "$CATALOG")
  [[ -z ${name:-} ]] && { warn "unknown id: $id"; return 1; }
  name="${name//_/ }"
  usage="$full"; note=""
  if [[ $full == *" # "* ]]; then usage="${full%% # *}"; note="${full##* # }"; fi
  clear
  printf '%s%s%s  %s[%s]%s\n\n' "$C_B" "$name" "$C_0" "$C_D" "$cat" "$C_0"
  printf 'install : %s %s\n' "$method" "$target"
  printf 'usage   : %s\n' "$usage"
  [[ -n $note ]] && printf 'note    : %s\n' "$note"
  echo
  if have "$id"; then ok "installed"; else warn "not installed: ./install.sh --only $id"; fi
  echo
  read -rp "target (blank = skip): " t
  if [[ -n $t ]]; then
    local cmd="${usage//\{target\}/$t}"; echo; dim "$cmd"; echo
    read -rp "run? [y/N] " r; [[ ${r,,} == y* ]] && eval "$cmd"
  fi
  read -rp "enter to continue" _
}

case "${1:-}" in
  ""|-i) if command -v fzf >/dev/null; then
           pick=$(awk -F'\t' 'NR>1&&$0!~/^#/{print $2"\t"$1"\t"$3}' "$CATALOG" | sort |
             fzf --prompt='tool> ' --height=90% --delimiter='\t' --with-nth=1,3 | cut -f2)
           [[ -n $pick ]] && entry "$pick"
         else
           i=0; ids=()
           while IFS=$'\t' read -r cat id name; do ids+=("$id"); printf '%3d) %-14s %s\n' "$i" "$cat" "$name"; ((i++)); done \
             < <(awk -F'\t' 'NR>1&&$0!~/^#/{print $2"\t"$1"\t"$3}' "$CATALOG" | sort)
           read -rp "number> " n; [[ -n ${ids[$n]:-} ]] && entry "${ids[$n]}"
         fi ;;
  -l) awk -F'\t' 'NR>1&&$0!~/^#/{printf "%-24s %-12s %s\n",$1,$2,$3}' "$CATALOG" ;;
  -s) awk -F'\t' -v q="$2" 'NR>1&&tolower($0)~tolower(q){printf "%-24s %-12s %s\n",$1,$2,$3}' "$CATALOG" ;;
  *)  entry "$1" ;;
esac
