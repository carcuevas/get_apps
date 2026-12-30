# get_apps

## Intro

This started when I was using Arch Linux and not trusting some AUR repos, so I grabbed the files myself from the official sources (many times straight from the official GitHub). Now the idea is to take this further and support **Linux and macOS** on both **AMD64 and ARM64** — always using official packages only, no third-party repos.

> Apps distributed as `.AppImage` are Linux-only by nature and won't be ported to macOS.

## Prerequisites

- `bash`, `wget` or `curl`
- `tar`, `unzip`
- `sudo` access for system-wide installs on Linux (macOS installs never need it)

## How it works

`./getapp list` shows the applications available for the current OS, distro
backend, and CPU architecture. The list comes from the local package definitions.

Scripts handle downloading, extracting, symlinking, and desktop integration automatically. Some auto-fetch the latest release — no version needed:

```bash
sudo ./getapp install bitwarden
sudo ./getapp install 1password
sudo ./getapp install logcli
```

Use `-v` to select a specific version or to install an app that requires one:

```bash
sudo ./getapp install tidal -v 6.0.1
sudo ./getapp install terraform -v 1.8.0
sudo ./getapp install postman -v 11.0.0
```

On Linux, scripts install to `/opt/{app}`, create a symlink in `/usr/local/bin`, and set up the desktop menu entry with icon. macOS installs are per user, see [macOS](#macos). Don't forget to add `/usr/local/bin` to your PATH if it's not there already:

```bash
export PATH=$PATH:/usr/local/bin   # add to ~/.bashrc or ~/.zshrc
```

## Uninstall

On NixOS, run these commands as the same regular user who installed the app.
Use `sudo` for system-wide GetApps installations on other Linux distributions.
On macOS, run it without `sudo`, except to remove an older install from
`/usr/local/opt`. Run the Boosteroid uninstall as your regular user on every distro.

```bash
./getapp uninstall terraform --dry-run
./getapp uninstall terraform
./getapp uninstall logcli
```

GetApps removes its package and launcher, along with any matching desktop entry
and icon. On NixOS, removing the package link releases GetApps' garbage collection
root. Nix can reclaim the store files once their other references are gone.
User configuration and projects outside the installation directories stay in
place. Boosteroid's portable release directories include its rollback copies
and logs stored beside the binary. For native installations, uninstall also
removes older versions that GetApps marked when installing them.

## macOS

Run GetApps as your regular user, without `sudo`:

```bash
./getapp install kitty
./getapp install ferdium
./getapp install winbox -v 4.5
./getapp install terraform
```

App bundles (Ferdium, kitty, WinBox) go to `~/Applications`.
Command-line tools (logcli, Packer, Terraform) go to
`~/.local/share/getapp/packages`. Commands for both go to `~/.local/bin`, so add
it to your PATH:

```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zprofile
```

GetApps checks the kitty and Ferdium downloads against the SHA-256 that GitHub
records, and WinBox 4.5 against a pinned checksum. It does not replace an app in
`~/Applications` that it did not install. `./getapp update` updates only the
apps you installed with GetApps; WinBox needs `-v`.

Earlier versions installed to `/usr/local/opt`. Remove those with
`sudo ./getapp uninstall APP`.

Run the macOS tests on Linux with `bash tests/macos.sh`. They mock the macOS
tools.

## NixOS

On x86-64 NixOS, run GetApps as your regular user.

```bash
./getapp install ferdium -v 7.2.3
./getapp install winbox -v 4.5
./getapp install bitwarden
./getapp install 1password
```

GetApps downloads the upstream Ferdium AppImage or MikroTik ZIP, then passes that
file to Nix. Nix provides the AppImage runtime for Ferdium and patches WinBox to
find its libraries. The NixOS installer checks SHA-256 for the two versions shown
above. Other versions use the vendor HTTPS download and do not have a pinned
checksum.

### ARM64 NixOS

Ferdium, WinBox, Bitwarden, 1Password, LogCLI, Terraform, KeePassXC, Slacky, and
Pritunl also install on ARM64 NixOS with the same commands. GetApps uses each
vendor's ARM64 download where one exists.

- **Bitwarden** uses the `arm64.tar.gz` release because there is no ARM64
  AppImage. It is checked against the GitHub release SHA-256.
- **Ferdium** uses the `arm64.deb` release. The pinned SHA-256 covers 7.2.3.
- **1Password** uses the latest stable `aarch64` archive, verified with the
  same GnuPG signature check as x86-64.
- **WinBox** has no ARM64 Linux build and runs through FEX. See
  [WinBox on ARM64 Linux](#winbox-on-arm64-linux).
- **Pritunl** (`pritunl-client` and `pritunl-desktop`) has no ARM64 Linux build.
  GetApps compiles the CLI and daemon natively from the official source tag. Only
  version 1.4.4823.50 is supported, with pinned source and Go module checksums.

Nix runs the Bitwarden and Ferdium Electron builds in the same FHS environment
it uses for AppImages.

Grafana LogCLI and HashiCorp Terraform support both x86-64 and ARM64 NixOS.
Run these commands as your regular user to install the latest upstream releases.
Use `-v VERSION` to select a specific release.

```bash
./getapp install logcli
./getapp install terraform
```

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

On NixOS, `getapp update` updates GetApps installs of Ferdium, Bitwarden,
1Password, Boosteroid, KeePassXC, LogCLI, Slacky, and Terraform. Use `getapp update APP`
to update one of them.
WinBox version changes use `getapp update winbox -v VERSION`. Use `-v VERSION`
to select a specific Bitwarden release. The NixOS 1Password installer always
pulls the latest stable release.

### WinBox on ARM64 Linux

MikroTik publishes WinBox for Linux only as x86-64. On every ARM64 distro,
including NixOS, GetApps installs that build for the current user and runs it
through [FEX](https://fex-emu.com). Install FEX and `unzip` first, then run this as
your regular user, without `sudo`:

```bash
./getapp install winbox -v 4.5
```

This creates:

- `~/bin/winbox_4.5`, with the contents of MikroTik's ZIP
- `~/bin/winbox`, a symlink to the installed version
- `~/.local/share/applications/winbox.desktop`, which starts WinBox with FEX
- `~/.local/bin/winbox`, a terminal launcher

GetApps uses `/run/current-system/sw/bin/FEX` when it exists and otherwise looks
for `FEX` in your `PATH`. Installing over an existing `~/bin/winbox_VERSION`
replaces the vendor files in it, and GetApps manages that directory from then on.
On distros other than NixOS, remove an older box64 install from `/opt` with
`sudo ./getapp uninstall winbox`.

### Slacky on NixOS (ARM64)

Slack publishes no Linux ARM64 client. [Slacky](https://github.com/andirsun/Slacky)
is a third-party Electron wrapper around the Slack web app that ships an ARM64
AppImage. On ARM64 NixOS, run this as your regular user:

```bash
./getapp install slacky
./getapp update slacky
```

GetApps downloads the AppImage from the Slacky GitHub release and checks it
against the SHA-256 digest GitHub records for that asset (requires `curl` and
`jq`). Nix wraps it with `appimageTools`. Open **Slacky** from the application
menu or run `~/.local/bin/slacky`. The desktop entry registers the `slack://`
URL handler so workspace sign-in links open in Slacky. Use `-v VERSION` to
select a specific release. Slacky has no x86-64 build. Use the official Slack
client on x86-64.

### KeePassXC on NixOS

On x86-64 or ARM64 NixOS, run these commands from the GetApps directory as
your regular user.

```bash
./getapp install keepassxc
./getapp update keepassxc
```

Install `curl`, `jq`, `gnupg` (2.4.1 or newer), and `util-linux` (for `flock`)
in your user environment or via `environment.systemPackages`. GetApps uses
Nix and the configured Nixpkgs input to build the AppImage compatibility
environment. Open **KeePassXC** from the application menu or run
`~/.local/bin/keepassxc`. In a Wayland session the launcher prefers native
Wayland and lets Qt fall back to XWayland. It respects an explicit
`QT_QPA_PLATFORM` setting. Hyprland can match the native app ID
`org.keepassxc.KeePassXC` or the XWayland class `keepassxc`.

GetApps selects the highest packaging revision in the latest stable GitHub
release for your architecture. It requires the official detached OpenPGP
signature and pins KeePassXC's primary signing fingerprint
`BF5A669F2272CF4324C1FDA8CFB4C2166397D0D2`. It also checks the upstream
`.DIGEST` sidecar and GitHub asset SHA-256 when published. Verification and
the Nix build finish before the active package link changes. Settings and
database files stay in their existing locations.
[KeePassXC release verification](https://keepassxc.org/verifying-signatures/)

### Pritunl Client on NixOS

For the graphical client on x86-64 or ARM64 NixOS, run this from the GetApps directory
on the VPN workstation as your regular user.

```bash
./getapp install pritunl-desktop -v 1.4.4823.50
```

The workstation's NixOS VPN module provides the system-wide
`pritunl-client.service`. When the unit exists, GetApps uses `sudo` to point
`/nix/var/nix/profiles/pritunl-client` at the verified package and activate
the daemon. If the unit is missing, apply the VPN module on the workstation
and rerun the same GetApps command.

Open **Pritunl Client** in the application launcher, or run `pritunl-desktop`.
On a first connection that requires device approval, the app displays the
registration key on the profile. You can remove the old GetApps launcher and
package link once the desktop client works.

```bash
./getapp uninstall pritunl-client
```

#### CLI-only installation

Install the CLI and daemon from Pritunl's official GitHub release on x86-64, or
build them from the official source on ARM64.
GetApps verifies the archive's SHA-256 and builds the NixOS launchers as your
regular user.

```bash
./getapp install pritunl-client -v 1.4.4823.50
```

Update with `./getapp update pritunl-client -v VERSION` or
`./getapp update pritunl-desktop -v VERSION`. Both packages use the same
system profile. Changing the package in that profile restarts the daemon
and interrupts active tunnels. Reinstalling the package already in use
leaves a running daemon alone and starts it if it is stopped.
Check the unit with `systemctl is-active pritunl-client.service` and the CLI
with `pritunl-client list -j`.

To pick up the OpenResolv fix, rebuild even if the version you installed is
already `1.4.4823.50`. The updated package uses the host's OpenResolv settings
and lets `wg-quick` update `/etc/resolv.conf` when the tunnel comes up or goes
down.

#### Switch back from Pritunl Desktop

Quit Pritunl Desktop, then run this from GetApps on the NixOS workstation.
The commands install the CLI, repoint the daemon, and remove the GetApps desktop
links after the CLI can read your profiles.

```bash
./getapp install pritunl-client -v 1.4.4823.50 &&
  ~/.local/bin/pritunl-client list -j &&
  ./getapp uninstall pritunl-desktop
```

Reinstall and enable [Pritunl Manager for Noctalia](../noctalia-pritunl-manager/README.md#install).

## Boosteroid

On x86-64 Linux, including NixOS, run these commands as your regular user.
GetApps uses `wget`, GNU `tar` and coreutils, and `flock` from util-linux.

```bash
./getapp install boosteroid
./getapp update boosteroid
```

Launch **Boosteroid** from your application menu or run
`~/.local/bin/boosteroid`. If Boosteroid is missing from application search,
`./getapp update boosteroid` refreshes its desktop entry even when the client
is already up to date. The client comes from Boosteroid's rolling portable
archive. GetApps downloads it over HTTPS with `wget`, checks that the archive
contains a single regular `Boosteroid` member, and extracts the original x86-64
ELF. The launcher starts it from its own application directory because the
vendor RUNPATH includes the working directory. [Official portable archive](https://boosteroid.com/linux/installer/boosteroid_portable.tar)

Each release records the local archive SHA-256 in `archive.sha256` and the
executable SHA-256 in `executable.sha256`. These hashes detect changes and
check the installed bytes. They provide no independent verification of vendor
authenticity. The archive observed during integration had SHA-256
`478b379c0f58c9a368bced380eff6cbeaed9ff2f49c912c815f2f84d51648eaa`.
Install and update commands always use the vendor's current archive at that URL.

The active release is linked at
`${XDG_DATA_HOME:-$HOME/.local/share}/getapp/packages/boosteroid`. Updates skip
an unchanged, intact release and atomically switch to a staged release after
successful installation. Older release directories are kept under
`boosteroid-releases` so they can be used after a rollback. On NixOS each
release also keeps its own Nix GC root. Rerun `./getapp install boosteroid` to refresh
the launcher or rebuild the compatibility wrapper with a different
`GETAPP_NIXPKGS` even when the vendor archive is unchanged.

To roll back after an update, quit Boosteroid and switch the active link to
the previous release.

```bash
packages="${XDG_DATA_HOME:-$HOME/.local/share}/getapp/packages"
mkdir -p "$packages/.locks"
flock "$packages/.locks/boosteroid" bash -eu -c '
    current="$1/boosteroid"
    previous=$(readlink -e -- "$current/previous")
    stage=$(mktemp -d "$1/.boosteroid-rollback.XXXXXXXX")
    trap '\''rm -rf -- "$stage"'\'' EXIT
    ln -s -- "$previous" "$stage/current"
    mv -fT -- "$stage/current" "$current"
' bash "$packages"
```

### Graphics, audio, and gamepads

The NixOS launcher uses a dedicated `buildFHSEnv` wrapper from the existing
GetApps Nixpkgs input. The vendor executable stays in the private, writable
release directory so it can create `bstr_client.log` beside itself. If an older
GetApps installation fails with a read-only Nix store path for that log, run
`./getapp update boosteroid` to replace its launcher and release.
Updates run independently of system rebuilds and
require no global `nix-ld` configuration. On other Linux distributions, the
launcher uses the distro's glibc and runtime libraries. These include the
X11/XCB, Wayland, PulseAudio, ALSA, VA-API, OpenGL, VDPAU, NUMA, udev, font,
xz, PCRE2, and D-Bus libraries.

- Use a graphical session with XWayland enabled if running a Wayland
  compositor. The wrapper carries through the session's display and sockets.
- AMD hardware decoding uses the host's Mesa `radeonsi` VA-API driver and
  access to `/dev/dri/renderD*`. On NixOS the wrapper looks for the driver under
  `/run/opengl-driver/lib/dri`. Run `vainfo --display drm` as your regular user
  to check driver and codec availability.
- PipeWire audio uses its PulseAudio-compatible server. On NixOS this is
  `services.pipewire.pulse.enable`.
- Gamepads use the host's input devices and udev permissions. Connect the
  controller in the desktop session. If the device requires additional udev
  rules, configure them on the host. On NixOS, `hardware.steam-hardware.enable`
  supplies rules for supported controllers.

Run the platform list and Boosteroid regression tests on x86-64 Linux with
`bash tests/getapp.sh`. They use local fixtures and temporary user paths.

## Platform & Architecture Support

| Application        | Linux AMD64 | Linux ARM64 | macOS AMD64 | macOS ARM64 |
|--------------------|:-----------:|:-----------:|:-----------:|:-----------:|
| 1Password          | ✅          | ✅ NixOS    | 🔜          | 🔜          |
| Bitwarden          | ✅          | ✅          | 🔜          | 🔜          |
| Boosteroid         | ✅ Portable | —           | —           | —           |
| Brave              | ✅          | 🔜          | 🔜          | 🔜          |
| Darktable          | ✅          | 🔜          | 🔜          | 🔜          |
| Draw.io Desktop    | ✅          | 🔜          | 🔜          | 🔜          |
| Ferdium            | ✅ AppImage | ✅ deb      | ✅          | ✅          |
| kitty              | —           | —           | ✅          | ✅          |
| KeePassXC          | ✅ NixOS    | ✅ NixOS    | —           | —           |
| Logcli (Grafana)   | ✅          | ✅          | ✅          | ✅          |
| Packer             | ✅          | ✅          | ✅          | ✅          |
| Postman            | ✅          | 🔜          | 🔜          | 🔜          |
| Pritunl Client     | ✅ NixOS    | ✅ NixOS (source) | —           | —           |
| Pritunl Desktop    | ✅ NixOS    | ✅ NixOS (source) | —           | —           |
| Slacky (third-party Slack client) | — | ✅ AppImage, NixOS | — | —        |
| Terraform          | ✅          | ✅          | ✅          | ✅          |
| Tidal Hi-Fi        | ✅ AppImage | —           | —           | —           |
| VS Code            | ✅          | 🔜          | —           | —           |
| WinBox             | ✅          | ✅ ‡        | ✅ †        | ✅ †        |

✅ = working · 🔜 = planned · — = not available from vendor or not packaged here  
† WinBox macOS is a universal binary (Intel + Apple Silicon) in a single DMG  
‡ WinBox Linux ARM64 runs the x86_64 build through [FEX](https://fex-emu.com), which you install separately. See [WinBox on ARM64 Linux](#winbox-on-arm64-linux)
