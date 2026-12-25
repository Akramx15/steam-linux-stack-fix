# Steam Linux Stack Fix (`steamrt64`)

Complete root-cause postmortem, architecture documentation, and reproducible patches for running **Headcrab (`h3adcr-b`) + SLSsteam + Millennium v3.7.0 + LuaToolsLinux v1.9 + ACCELA** together on modern 64-bit Linux Steam (`steamrt64` / SteamRT3).

**Live GitHub Page:** https://akramx15.github.io/steam-linux-stack-fix/

---

## Summary of Issues Resolved

| # | Component | Symptom | Root Cause | Fix |
|---:|---|---|---|---|
| 1 | **Headcrab (`h3adcr-b`)** | `SteamClientVersion Incompatible`, missing `steam_client_publicbeta_steamrt64.manifest` | Native Steam was mid-update/reinstall so `steam_client_steamrt64.manifest` did not exist yet, causing `NativeClientCheck` to fall back to beta manifest lookup. | Let Steam finish updating (`1794536281`, matching `HeadcrabCompatibleClientVer=1794536281`). |
| 2 | **Millennium Core** | Missing store button; `libmillennium` absent from `steam` / `steamwebhelper` maps | Legacy install only hooked 32-bit `ubuntu12_32/libXtst.so.6`. Steam's 64-bit `steamrt64` container requires 64-bit hooks under `/run/host/usr/lib/millennium/`. | Upgraded to official Millennium **v3.7.0** (SHA-256 verified) and created `ubuntu12_32`, `ubuntu12_64`, and `steamrt64` `libXtst.so.6` symlinks. |
| 3 | **LuaToolsLinux (1.7 → 1.9)** | Outdated plugin warning; `/tmp/luatools_bridge.log` failing with `python3: command not found` | LuaTools 1.9 spawns `web_bridge_server.py` inside Steam's `pressure-vessel` container (no `python3`), and old `.venv` targeted Python 3.14 instead of host Python 3.15. | Upgraded to **v1.9**, rebuilt `.venv` on Python 3.15, and moved `web_bridge_server.py` to a host `systemd --user` service (`luatools-bridge.service` on `127.0.0.1:38495`). |
| 4 | **Millennium 3.7 ↔ LuaTools Bridge** | Store button still missing; zero RPC calls reaching `127.0.0.1:38495` | (a) Millennium 3.7 serves `https://millennium.host/v1/themes/...` from `~/.steam/steam/millennium/themes/` instead of `steamui/`; (b) SDK's `startBrowser()` runs `window.Millennium = Millennium`, clobbering `luatools_bridge.js`; (c) Chrome 126 PNA headers & unguarded `MutationObserver`. | Symlinked `millennium/themes/LuaTools → ../../steamui/LuaTools`, protected `window.Millennium` via `Object.defineProperty` in `luatools_bridge.js`, added `Access-Control-Allow-Private-Network: true`, and guarded `document.body` observer. |
| 5 | **Privacy (`donateKeys`)** | `auto_update.py` uploaded 15 local decryption keys + AppIDs on startup | `donateKeys` defaulted to `true` in `backend/data/settings.json` and `backend/settings/options.py`. | Disabled `donateKeys` (`false` in `settings.json` and `default=False` in `options.py`). |
| 6 | **ACCELA (`AppImage`)** | Froze indefinitely at `Attempting to fetch app info ... using steam.client...` on `:27017` | Outbound TCP `27017` (`netfilter` CM) is dropped (`SYN-SENT`) on the network while WebSocket CMs on port `443` connect immediately. `steam.client.SteamClient()` defaults to `PROTOCOL_TCP` with no socket timeout. | Added [`patches/accela/ws_patch/sitecustomize.py`](patches/accela/ws_patch/sitecustomize.py) via `PYTHONPATH` in [`patches/accela/run.sh`](patches/accela/run.sh) to force `PROTOCOL_WEBSOCKET`, prioritize `:443`, set an 8s connect timeout, and reset `WSConnection` state per retry. |

---

## Repository Layout

```text
.
├── .github/workflows/pages.yml          # GitHub Pages workflow deploying docs/
├── docs/
│   ├── .nojekyll
│   └── index.html                       # Interactive engineering report & patch explorer
├── patches/
│   ├── accela/
│   │   ├── run.sh                       # ACCELA launcher wrapper with PYTHONPATH injection
│   │   └── ws_patch/sitecustomize.py    # Forces steam.client WebSocket CM transport (:443)
│   └── luatools/
│       └── luatools_bridge.js           # Non-clobbering window.Millennium RPC bridge
├── scripts/
│   └── apply-all-fixes.sh               # Idempotent userspace setup/verification script
├── systemd/
│   └── luatools-bridge.service          # Host systemd user unit for LuaTools RPC bridge
├── LICENSE
└── README.md
```

---

## Quick Usage

Preview what the userspace helper would configure:

```bash
./scripts/apply-all-fixes.sh --dry-run
```

Apply userspace fixes (themes symlink, protected `luatools_bridge.js`, `luatools-bridge.service`, ACCELA WebSocket patch, and `donateKeys: false`):

```bash
./scripts/apply-all-fixes.sh
```

Future-proof against strict canonical VFS confinement by copying `steamui/LuaTools/` directly into `millennium/themes/LuaTools/` instead of symlinking:

```bash
./scripts/apply-all-fixes.sh --copy-theme
```

> **Note:** Upgrading Millennium binaries in `/usr/lib/millennium` requires administrator privileges (`curl -fsSL "https://steambrew.app/install.sh" | bash`). Everything in `scripts/apply-all-fixes.sh` operates strictly in `$HOME`.

---

## Millennium v3.8.0 & v3.9.0 Compatibility Audit (`2026-12-25`)

Static audit against `SteamClientHomebrew/Millennium` `v3.7.0..v3.9.0` upstream diffs:

| Release | Commit | Change | Impact on This Stack |
|---|---|---|---|
| `v3.7.0` | `779f7a0` | `RTLD_LAZY \| RTLD_LOCAL \| RTLD_DEEPBIND`, `-fno-gnu-unique`, `-Wl,--exclude-libs,ALL` | Prevents `libstdc++` symbol collisions under SteamRT3 (`steamrt64`). |
| `v3.8.0` | `12ff47d` | Bootstrap loads `libmillennium_x64.so` from its own directory; adds `/run/parent/usr/lib/x86_64-linux-gnu` to RPATH | Keeps container-relative `steamrt64/libXtst.so.6` preload working and locates OpenSSL under Flatpak. |
| `v3.9.0` | `04bfb68` | Adds `vfs_access::confine()` (checks `millennium.host/v1/themes/` against `<millennium>/themes` via `path.lexically_normal()`), echoes request `Origin` + `Vary: Origin` instead of `*`, and restricts non-permitted origins | The `millennium/themes/LuaTools → ../../steamui/LuaTools` symlink **still passes** `lexically_normal()` today. Use `--copy-theme` if a future release switches to `weakly_canonical()`. |
| `v3.9.0` | `04bfb68` | Adds `ffi_access` (web pages only receive `binding_name` & `plugin_console_binding_name`, blocks `core` mutations, redacts `Core_GetBackendConfig` to `themes`, isolates `checkout.steampowered.com` as `styles_only`) | Non-`core` plugins (e.g. `luatools`) stay allowed on Steam origins. `luatools_bridge.js` forwards `luatools` RPCs directly to `127.0.0.1:38495/rpc`, and Steam-origin guards still allow `window.Millennium` wrapping. |
| `v3.9.0` | `2d9a274`, `e8d4da7`, `2f97a5a` | Keeps WebKit sessions attached across navigation; adds hook-missing UI notice and missing-export SDK warnings | Helpful diagnostics if `steamrt64/libXtst.so.6` is overwritten by a Steam update. |

---

## Verified Behavior

Verified live on Linux (`steamrt64`, Millennium **v3.7.0**, 2026-12-16); `v3.8.0`/`v3.9.0` compatibility above is audited statically against upstream release diffs:

- **SLSsteam (`steamrt64`):** `Loaded successfully` in `~/.SLSsteam.log`.
- **Millennium v3.7.0:** Injected into `steamrt64/steam` and `steamwebhelper`; Store UI injects LuaTools button and context menu items.
- **LuaTools RPC Bridge (`127.0.0.1:38495`):** `OPTIONS` returns `Access-Control-Allow-Private-Network: true`; `GetSettingsConfig` reports `donateKeys: False`.
- **ACCELA (`AppImage`):** Connects via `cmp2-fra1.steamserver.net:443` WebSocket, completes anonymous login & `CMsgClientPICSProductInfoRequest`, and opens depot selection in ~7 seconds.
