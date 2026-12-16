#!/usr/bin/env bash
set -euo pipefail
ACCELA_INSTALL_DIR="$(cd -- "$(dirname -- "$(realpath -- "$0")")" && pwd)"
cd -- "$ACCELA_INSTALL_DIR"
export PYTHONPATH="$ACCELA_INSTALL_DIR/ws_patch${PYTHONPATH:+:$PYTHONPATH}"
exec "$ACCELA_INSTALL_DIR/ACCELA.AppImage" "$@"
