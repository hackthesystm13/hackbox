#!/usr/bin/env bash
set -uo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"; source "$ROOT/lib/common.sh"
confirm "remove cloned tools and downloaded binaries? (apt packages stay)" || exit 0
rm -rf "$ROOT/tools"/* "$ROOT/bin"/* "$ROOT/.state"
ok "local tools removed"
