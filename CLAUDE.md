# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Repo Is

**get_apps** is a collection of Bash scripts for installing desktop applications on Linux and macOS directly from official sources — a safer alternative to AUR and other thigns. Each script in `bin/` handles one application end-to-end.

## Running and testing

No build system. The main entry point is `getapp` at the repo root:

```bash
sudo ./getapp install terraform          # installs latest version automatically (no sudo on macOS)
sudo ./getapp install terraform -v 1.8.0 # installs a specific version
./getapp list                            # list all available apps
./getapp install terraform --dry-run    # preview the install
```

To lint:
```bash
shellcheck getapp lib/common.sh apps/*.sh
```

## Architecture

```
getapp          # single entry point — argument parsing, loads app config, calls install_app()
lib/
  common.sh     # all shared logic: platform detection, download, extract, symlinks, desktop, version helpers
  icons/        # app icons (PNG)
  *.desktop     # desktop menu entry files
  _APP_.desktop # sed template for apps without a custom .desktop
apps/
  terraform.sh  # per-app config: ~10 lines of variables + url_{os}_{arch}() functions
  ...           # one file per app
```

`getapp` sources `lib/common.sh` then the chosen `apps/{app}.sh`, detects platform, and calls `install_app()` from common.sh.

## How install_app() works

1. If `get_latest()` is defined in the app config — fetch latest version via API
2. If still no version and `VERSIONED=true` — die with "requires a version"
3. Call `url_{OS}_{ARCH}()` from app config to build the download URL; die if function missing (platform not supported)
4. Download to `/tmp/`, extract, move to `DEST_DIR`
5. If `post_extract()` defined in app config — called with `(TMP_EXTRACT, DEST_DIR)` for custom renames
6. Create versioned symlink `/opt/{pkg}` → `/opt/{pkg}_{version}` (if `VERSIONED=true`)
7. Symlink binary into `BIN_DIR`
8. Install desktop entry + chrome-sandbox perms if needed
9. If `post_install()` defined — called for any extra steps (e.g. VS Code's second `.desktop` file)

An app can replace this whole flow on ARM64 Linux (every distro, NixOS included) by defining `install_linux_arm64(url)` and `uninstall_linux_arm64()`. They run as the regular user with per-user paths. WinBox uses this to install in `~/bin` and run through FEX.

## Install paths by OS

| | Linux | macOS |
|---|---|---|
| App root | `/opt/{app}_{ver}` | `~/.local/share/getapp/packages/{app}_{ver}`, or `~/Applications/{MACOS_APP}` for app bundles |
| Binary | `/usr/local/bin/{app}` | `~/.local/bin/{app}` |
| Desktop | `/usr/share/applications/` | (skipped) |

macOS installs always run as the regular user (`lib/macos.sh`), and must work with bash 3.2 and BSD tools. Test them with `bash tests/macos.sh`.

## App config variables

| Variable | Required | Default | Notes |
|---|---|---|---|
| `PKG` | yes | — | install dir name and binary symlink name |
| `EXEC_FILE` | yes | — | actual executable filename inside install dir |
| `ARCHIVE_FORMAT` | yes | — | `tar.gz`, `zip`, `appimage`, or `deb`. Default/fallback only — if `url_{os}_{arch}()` ends in a recognized extension (`.tar.gz`, `.zip`, `.AppImage`, `.deb`), that wins. Lets one app ship a different format per arch (e.g. AppImage on amd64, `.deb` on arm64). `.deb` extraction pulls the `data.tar.*` payload out of the package via `ar`/`tar` — no `dpkg` required. |
| `VERSIONED` | no | `true` | `false` for always-latest apps (bitwarden, 1password) |
| `MACOS_APP` | no | — | bundle name inside the DMG; installed to `~/Applications` on macOS |
| `MACOS_LINKS` | no | — | space-separated paths inside the bundle to symlink into `~/.local/bin`; without it, a launcher named `PKG` opens the app |
| `NEEDS_DESKTOP` | no | `false` | installs `.desktop` entry on Linux |
| `NEEDS_CHROME_SANDBOX` | no | `false` | sets setuid root on `chrome-sandbox` (Electron apps) |

## Adding a new app

1. Create `apps/{name}.sh` — set the variables above, define `get_latest()` (or omit if version always required), define `url_linux_amd64()` and any other supported platform functions
2. Add icon PNG to `lib/icons/{name}.png`
3. Add a custom `.desktop` file to `lib/` if the generic template isn't sufficient
4. Test: `./getapp install {name} --dry-run`
