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
| Slacky             | —           | ✅ AppImage | —           | —           |
| Terraform          | ✅          | ✅          | ✅          | ✅          |
| Tidal Hi-Fi        | ✅ AppImage | —           | —           | —           |
| VS Code            | ✅          | 🔜          | 🔜          | 🔜          |
| WinBox             | ✅          | ✅ ‡        | ✅ †        | ✅ †        |

✅ = working · 🔜 = planned · — = not available from vendor  
† WinBox macOS is a universal binary (Intel + Apple Silicon) in a single DMG  
‡ WinBox Linux ARM64 runs the x86_64 build through [box64](https://github.com/ptitSeb/box64), installed from your distro's repos (pacman/apt/dnf)
