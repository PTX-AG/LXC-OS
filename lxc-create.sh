#!/usr/bin/env bash
set -euo pipefail

SCRIPT_VERSION="Production-2027-01-02-back"

echo "LXC-Create Script Version: $SCRIPT_VERSION"
echo ""

# Project-owned bootstrap source for curl | bash execution.
LXC_OS_RAW_URL="${LXC_OS_RAW_URL:-https://raw.githubusercontent.com/PTX-AG/LXC-OS/main}"
RUNTIME_FILES=(
  common.sh
  build.func
  core.func
  error_handler.func
)

# Return success only when a directory contains the complete maintained runtime.
# @param $1 Runtime directory to validate.
runtime_bundle_complete() {
  local runtime_dir=$1
  local runtime_file

  for runtime_file in "${RUNTIME_FILES[@]}"; do
    [[ -f "${runtime_dir}/${runtime_file}" ]] || return 1
  done
}

# Download the complete maintained runtime into an isolated directory.
# @param $1 Destination runtime directory.
download_runtime_bundle() {
  local runtime_dir=$1
  local runtime_file
  local runtime_target

  echo "Downloading project runtime files..."
  for runtime_file in "${RUNTIME_FILES[@]}"; do
    runtime_target="${runtime_dir}/${runtime_file}"
    mkdir -p "$(dirname "$runtime_target")"
    curl -fsSL "${LXC_OS_RAW_URL}/${runtime_file}" -o "$runtime_target" || {
      echo "Failed to download ${runtime_file} from ${LXC_OS_RAW_URL}"
      return 1
    }
  done
}

# A standalone payload must not mistake its temporary parent for a local checkout.
SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
  SCRIPT_DIR="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)"
fi

if [[ -n "$SCRIPT_DIR" ]] && runtime_bundle_complete "$SCRIPT_DIR"; then
  LIB_DIR="${SCRIPT_DIR}"
else
  TMP_RUNTIME_DIR="$(mktemp -d)"
  LIB_DIR="${TMP_RUNTIME_DIR}"
  download_runtime_bundle "$TMP_RUNTIME_DIR"
fi

# Avoid nounset issues when sourced libs read SSH_* variables
export SSH_CLIENT="${SSH_CLIENT:-}"
export SSH_TTY="${SSH_TTY:-}"
export SSH_CONNECTION="${SSH_CONNECTION:-}"

# shellcheck disable=SC1091
source "${LIB_DIR}/common.sh"

APP="LXC-Create"
var_tags="${var_tags:-Base}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-2048}"
var_disk="${var_disk:-8}"
var_os="${var_os:-debian}"
var_version="${var_version:-12}"
var_unprivileged="${var_unprivileged:-1}"

header_info "$APP"
variables
color
catch_errors

start
build_container
lxc_create_post_install
description
