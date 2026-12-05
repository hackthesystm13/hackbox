#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOLS_DIR="${TOOLS_DIR:-$ROOT/tools}"
BIN_DIR="${BIN_DIR:-$ROOT/bin}"
CATALOG="$ROOT/catalog/tools.tsv"
DEPS="$ROOT/catalog/deps.tsv"
STATE="$ROOT/.state"
DRY_RUN="${DRY_RUN:-0}"
ASSUME_YES="${ASSUME_YES:-0}"

C_R=$'\e[31m'; C_G=$'\e[32m'; C_Y=$'\e[33m'; C_B=$'\e[36m'; C_D=$'\e[2m'; C_0=$'\e[0m'
log()  { printf '%s[*]%s %s\n' "$C_B" "$C_0" "$*"; }
ok()   { printf '%s[+]%s %s\n' "$C_G" "$C_0" "$*"; }
warn() { printf '%s[!]%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
die()  { printf '%s[x]%s %s\n' "$C_R" "$C_0" "$*" >&2; exit 1; }
dim()  { printf '%s%s%s\n' "$C_D" "$*" "$C_0"; }

run() { if (( DRY_RUN )); then printf '    %s\n' "$*"; return 0; fi; eval "$@"; }
confirm() { (( ASSUME_YES )) && return 0; read -rp "$1 [y/N] " r; [[ "${r,,}" == y* ]]; }

SUDO=""; [[ $EUID -ne 0 ]] && SUDO="sudo"

detect_os() { [[ -f /etc/os-release ]] || die "unsupported OS"; . /etc/os-release; echo "${ID:-unknown}"; }
detect_arch() { case "$(uname -m)" in x86_64|amd64) echo amd64 ;; aarch64|arm64) echo arm64 ;; *) uname -m ;; esac; }

ensure_dirs() { mkdir -p "$TOOLS_DIR" "$BIN_DIR" "$STATE" "$ROOT/docs"; }

rows() { local c="${1:-}"; awk -F'\t' -v c="$c" 'NR>1 && ($0 !~ /^#/) && (c=="" || $2==c)' "$CATALOG"; }
categories() { awk -F'\t' 'NR>1 && $0 !~ /^#/ {print $2}' "$CATALOG" | sort -u; }
have() {
  local id="$1" b=""
  b=$(awk -F'\t' -v i="$id" '$1==i{print $2}' "$ROOT/catalog/binmap.tsv" 2>/dev/null)
  if [[ -n $b ]]; then
    if [[ $b == /* ]]; then [[ -e $b ]] && return 0 || return 1; fi
    command -v "$b" >/dev/null 2>&1 && return 0
    [[ -x "$BIN_DIR/$b" ]] && return 0
    return 1
  fi
  command -v "$id" >/dev/null 2>&1 || [[ -x "$BIN_DIR/$id" ]]
}
mark() { echo "$1" >> "$STATE/installed"; }
is_marked() { [[ -f "$STATE/installed" ]] && grep -qxF "$1" "$STATE/installed"; }
deps_for() { awk -v c="$1" '$1==c{$1=""; sub(/^ /,""); print}' "$DEPS"; }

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
