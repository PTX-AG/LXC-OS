#!/usr/bin/env bash
# Download the flat Production bundle into a private directory.
set -euo pipefail

base="${LXC_OS_RAW_URL:-https://raw.githubusercontent.com/PTX-AG/LXC-OS/main}"
bundle=$(mktemp -d)
files=(lxc-create.sh common.sh build.func core.func error_handler.func)
cleanup_bundle() {
  local file
  for file in "${files[@]}"; do
    rm -f -- "$bundle/$file"
  done
  rmdir -- "$bundle"
}
trap cleanup_bundle EXIT
for file in "${files[@]}"; do
  curl -fsSL "${base%/}/$file" -o "$bundle/$file" || {
    echo "Could not download $file. Installation stopped." >&2
    exit 1
  }
done
bash "$bundle/lxc-create.sh" "$@"
