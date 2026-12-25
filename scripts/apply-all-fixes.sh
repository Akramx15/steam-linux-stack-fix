#!/usr/bin/env bash
set -euo pipefail

# Idempotent userspace fixer for Millennium v3.7-v3.9 + LuaTools v1.9 + ACCELA on Linux.

DRY_RUN=0
COPY_THEME=0
for arg in "$@"; do
    case "$arg" in
        --dry-run|-n)
            DRY_RUN=1
            ;;
        --copy-theme)
            COPY_THEME=1
            ;;
        *)
            echo "Usage: $0 [--dry-run] [--copy-theme]" >&2
            exit 1
            ;;
    esac
done

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
STEAM_DIR="${HOME}/.local/share/Steam"
STEAM_LINK="${HOME}/.steam/steam"
LUATOOLS_DIR="${HOME}/.local/share/millennium/plugins/luatools"
ACCELA_DIR="${HOME}/.local/share/ACCELA"
SYSTEMD_USER_DIR="${HOME}/.config/systemd/user"

log() { printf '[fix] %s\n' "$*"; }
run() {
    if [[ "$DRY_RUN" -eq 1 ]]; then
        printf '[dry-run] %s\n' "$*"
    else
        eval "$@"
    fi
}

log "Checking Steam directories..."
if [[ ! -d "$STEAM_DIR" ]]; then
    log "Warning: $STEAM_DIR does not exist; skipping Steam-specific symlinks."
else
    log "Ensuring Millennium v3.7-v3.9 theme path for LuaTools..."
    run "mkdir -p \"$STEAM_DIR/millennium/themes\" \"$STEAM_DIR/steamui/LuaTools\""
    if [[ "$COPY_THEME" -eq 1 ]]; then
        log "Using real directory copy (--copy-theme) for Millennium v3.9+ future-proofing..."
        run "rm -rf \"$STEAM_DIR/millennium/themes/LuaTools\" && mkdir -p \"$STEAM_DIR/millennium/themes/LuaTools\""
        run "cp -a \"$STEAM_DIR/steamui/LuaTools/.\" \"$STEAM_DIR/millennium/themes/LuaTools/\""
    else
        run "ln -sfn \"../../steamui/LuaTools\" \"$STEAM_DIR/millennium/themes/LuaTools\""
    fi

    if [[ -d "/usr/lib/millennium" && -d "$STEAM_LINK" ]]; then
        log "Ensuring Millennium 32/64/steamrt64 libXtst.so.6 preload symlinks..."
        run "mkdir -p \"$STEAM_LINK/ubuntu12_32\" \"$STEAM_LINK/ubuntu12_64\" \"$STEAM_LINK/steamrt64\""
        [[ -f /usr/lib/millennium/libmillennium_bootstrap_x86.so ]] && \
            run "ln -sf /usr/lib/millennium/libmillennium_bootstrap_x86.so \"$STEAM_LINK/ubuntu12_32/libXtst.so.6\""
        [[ -f /usr/lib/millennium/libmillennium_bootstrap_hhx64.so ]] && \
            run "ln -sf /usr/lib/millennium/libmillennium_bootstrap_hhx64.so \"$STEAM_LINK/ubuntu12_64/libXtst.so.6\""
        [[ -f /usr/lib/millennium/libmillennium_hhx64.so ]] && \
            run "ln -sf /usr/lib/millennium/libmillennium_hhx64.so \"$STEAM_LINK/ubuntu12_64/libmillennium_hhx64.so\""
        [[ -f /usr/lib/millennium/libmillennium_bootstrap_x64.so ]] && \
            run "ln -sf /run/host/usr/lib/millennium/libmillennium_bootstrap_x64.so \"$STEAM_LINK/steamrt64/libXtst.so.6\""
    fi

    log "Installing non-clobbering luatools_bridge.js..."
    run "cp -f \"$REPO_ROOT/patches/luatools/luatools_bridge.js\" \"$STEAM_DIR/steamui/LuaTools/luatools_bridge.js\""
    if [[ "$COPY_THEME" -eq 1 ]]; then
        run "cp -f \"$REPO_ROOT/patches/luatools/luatools_bridge.js\" \"$STEAM_DIR/millennium/themes/LuaTools/luatools_bridge.js\""
    fi
fi

if [[ -d "$LUATOOLS_DIR" ]]; then
    log "Ensuring donateKeys is disabled in LuaTools settings..."
    SETTINGS_JSON="$LUATOOLS_DIR/backend/data/settings.json"
    if [[ -f "$SETTINGS_JSON" ]]; then
        if [[ "$DRY_RUN" -eq 1 ]]; then
            log "[dry-run] Would set general.donateKeys = false in $SETTINGS_JSON"
        else
            python3 - "$SETTINGS_JSON" <<'PY'
import json, sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as fh:
    data = json.load(fh)
data.setdefault("values", {}).setdefault("general", {})["donateKeys"] = False
with open(path, "w", encoding="utf-8") as fh:
    json.dump(data, fh, indent=2)
PY
        fi
    fi

    if [[ -x "$LUATOOLS_DIR/.venv/bin/python3" ]]; then
        log "Installing/enabling systemd user unit luatools-bridge.service..."
        run "mkdir -p \"$SYSTEMD_USER_DIR\""
        run "cp -f \"$REPO_ROOT/systemd/luatools-bridge.service\" \"$SYSTEMD_USER_DIR/luatools-bridge.service\""
        if command -v systemctl >/dev/null 2>&1; then
            run "systemctl --user daemon-reload && systemctl --user enable --now luatools-bridge.service"
        fi
    else
        log "Note: $LUATOOLS_DIR/.venv/bin/python3 missing; rebuild venv before enabling luatools-bridge.service."
    fi
fi

if [[ -d "$ACCELA_DIR" ]]; then
    log "Installing ACCELA WebSocket CM (:443) patch..."
    run "mkdir -p \"$ACCELA_DIR/ws_patch\""
    run "cp -f \"$REPO_ROOT/patches/accela/ws_patch/sitecustomize.py\" \"$ACCELA_DIR/ws_patch/sitecustomize.py\""
    if [[ -f "$ACCELA_DIR/ACCELA.AppImage" ]]; then
        run "cp -f \"$REPO_ROOT/patches/accela/run.sh\" \"$ACCELA_DIR/run.sh\" && chmod +x \"$ACCELA_DIR/run.sh\""
    fi
fi

log "Done."
