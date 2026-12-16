# get_apps

## Intro

This started when I was using Arch Linux and not trusting some AUR repos, so I grabbed the files myself from the official sources (many times straight from the official GitHub). Now the idea is to take this further and support **Linux and macOS** on both **AMD64 and ARM64** — always using official packages only, no third-party repos.

> Apps distributed as `.AppImage` are Linux-only by nature and won't be ported to macOS.

## Prerequisites

- `bash`, `wget` or `curl`
- `tar`, `unzip`
- `sudo` access

## How it works

Scripts handle downloading, extracting, symlinking, and desktop integration automatically. Some auto-fetch the latest release — no version needed:

```bash
sudo ./getapp bitwarden
sudo ./getapp 1password
sudo ./getapp logcli
```

Others require a version string with `-v`:

```bash
sudo ./getapp tidal -v 6.0.1
sudo ./getapp terraform -v 1.8.0
sudo ./getapp postman -v 11.0.0
```

Scripts install to `/opt/{app}` on Linux or `/usr/local/opt/{app}` on macOS, create a symlink in `/usr/local/bin`, and set up the desktop menu entry with icon on Linux. Don't forget to add `/usr/local/bin` to your PATH if it's not there already:

```bash
export PATH=$PATH:/usr/local/bin   # add to ~/.bashrc or ~/.zshrc
```

## NixOS

On x86-64 NixOS, run GetApps as your regular user.

```bash
./getapp ferdium -v 7.2.3
./getapp winbox -v 4.5
./getapp bitwarden
./getapp 1password
```

GetApps downloads the upstream Ferdium AppImage or MikroTik ZIP, then passes that
file to Nix. Nix provides the AppImage runtime for Ferdium and patches WinBox to
find its libraries. The NixOS installer checks SHA-256 for the two versions shown
above. Other versions use the vendor HTTPS download and do not have a pinned
checksum.

Bitwarden uses the official GitHub release AppImage and verifies it against the
release's SHA-256 digest. It requires `curl` and `jq`. 1Password uses the latest
stable Linux archive from 1Password and verifies its signature with GnuPG
2.4.1 or newer. 1Password's desktop client is proprietary. The per-user
1Password install provides the desktop app. Connecting the browser extension
to the desktop app requires the system-level 1Password browser helper.

Launchers go in `~/.local/bin`. Desktop entries, icons, and links that keep the
Nix packages from being garbage-collected go under `$XDG_DATA_HOME` (defaults to
`~/.local/share`). Menu entries point directly to the launchers. Set
`environment.localBinInPath = true;` in your NixOS configuration to run the
launchers by name from a terminal. GetApps uses the
`nixpkgs` flake registry entry by default. Set `GETAPP_NIXPKGS` to a different
flake reference to use your own pin.

On NixOS, `getapp update` updates GetApps installs of Ferdium, Bitwarden, and
1Password. Use `getapp update APP` to update one of them. WinBox version changes
use `getapp update winbox -v VERSION`. Use `-v VERSION` to select a specific
Bitwarden release. The NixOS 1Password installer always pulls the latest stable
release.

## Platform & Architecture Support

| Application        | Linux AMD64 | Linux ARM64 | macOS AMD64 | macOS ARM64 |
|--------------------|:-----------:|:-----------:|:-----------:|:-----------:|
| 1Password          | ✅          | 🔜          | 🔜          | 🔜          |
| Bitwarden          | ✅          | ✅          | 🔜          | 🔜          |
| Brave              | ✅          | 🔜          | 🔜          | 🔜          |
| Darktable          | ✅          | 🔜          | 🔜          | 🔜          |
| Draw.io Desktop    | ✅          | 🔜          | 🔜          | 🔜          |
| Ferdium            | ✅ AppImage | 🔜          | 🔜          | 🔜          |
| Logcli (Grafana)   | ✅          | ✅          | ✅          | ✅          |
| Packer             | ✅          | ✅          | ✅          | ✅          |
| Postman            | ✅          | 🔜          | 🔜          | 🔜          |
| Slacky (third-party Slack client) | — | ✅ AppImage | —        | —           |
| Terraform          | ✅          | ✅          | ✅          | ✅          |
| Tidal Hi-Fi        | ✅ AppImage | —           | —           | —           |
| VS Code            | ✅          | 🔜          | 🔜          | 🔜          |
| WinBox             | ✅          | ✅ ‡        | ✅ †        | ✅ †        |

✅ = working · 🔜 = planned · — = not available from vendor  
† WinBox macOS is a universal binary (Intel + Apple Silicon) in a single DMG  
‡ WinBox Linux ARM64 runs the x86_64 build through [box64](https://github.com/ptitSeb/box64), installed from your distro's repos (pacman/apt/dnf)
