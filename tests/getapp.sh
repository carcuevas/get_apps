#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT

export HOME="$scratch/user home" XDG_DATA_HOME="$scratch/user data"
export TEST_OS=Linux TEST_ARCH=x86_64 TEST_DISTRO=native
export TEST_ARCHIVE="$scratch/portable.tar"
export REAL_GREP
REAL_GREP=$(command -v grep)

pwd_binary=$(type -P pwd)
echo_binary=$(type -P echo)
mkdir "$scratch/mock-bin" "$scratch/input"
export PATH="$scratch/mock-bin:$PATH"

cat > "$scratch/mock-bin/uname" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    -s) echo "$TEST_OS" ;;
    -m) echo "$TEST_ARCH" ;;
    *) exit 1 ;;
esac
EOF
cat > "$scratch/mock-bin/grep" <<'EOF'
#!/usr/bin/env bash
if [ "${*: -1}" = /etc/os-release ]; then
    [ "$TEST_DISTRO" = nixos ]
else
    exec "$REAL_GREP" "$@"
fi
EOF
cat > "$scratch/mock-bin/wget" <<'EOF'
#!/usr/bin/env bash
set -eu
if [[ "${*: -1}" = https://download.mikrotik.com/routeros/winbox/*/WinBox_Linux.zip ]]; then
    cp -- "$TEST_WINBOX_ZIP" "${*: -2:1}"
    exit
fi
[[ "$#" -eq 5 && "$2" = -O && "$4" = -- &&
    "$5" = https://boosteroid.com/linux/installer/boosteroid_portable.tar ]] || exit 1
cp -- "$TEST_ARCHIVE" "$3"
EOF
cat > "$scratch/mock-bin/nix" <<'EOF'
#!/usr/bin/env bash
if [ -n "${TEST_NIX_RUNTIME:-}" ]; then
    [ "${*: -2:1}" = --out-link ] && ln -s -- "$TEST_NIX_RUNTIME" "${*: -1}"
    exit "$?"
fi
echo "Simulated Nix build failure" >&2
exit 1
EOF
chmod +x "$scratch/mock-bin/"*

expect_failure() {
    if "$@" > "$scratch/failure.log" 2>&1; then
        echo "Expected failure: $*" >&2
        exit 1
    fi
}

check_list() {
    local required="$1" excluded="$2" list
    list=$("$repo/getapp" list)
    if [ -n "$required" ]; then
        grep -Fxq -- "  - $required" <<< "$list"
    fi
    if grep -Eq -- "^  - ($excluded)$" <<< "$list"; then
        echo "Unexpected app in $TEST_OS/$TEST_ARCH/$TEST_DISTRO list" >&2
        exit 1
    fi
}

check_list boosteroid 'keepassxc|pritunl-client|pritunl-desktop|slacky'
TEST_DISTRO=nixos check_list pritunl-desktop 'postman|localsend|packer'
TEST_DISTRO=nixos check_list boosteroid 'slacky'
TEST_ARCH=aarch64 check_list slacky 'boosteroid|pritunl-client|pritunl-desktop|postman'
TEST_DISTRO=nixos TEST_ARCH=aarch64 check_list terraform 'boosteroid'
for app in 1password bitwarden ferdium winbox pritunl-client pritunl-desktop; do
    TEST_DISTRO=nixos TEST_ARCH=aarch64 check_list "$app" 'boosteroid'
done
TEST_DISTRO=nixos TEST_ARCH=aarch64 check_list slacky 'boosteroid'
TEST_OS=Darwin TEST_ARCH=arm64 check_list winbox 'boosteroid|brave|keepassxc|pritunl-client'
TEST_DISTRO=nixos check_list keepassxc ''
TEST_DISTRO=nixos TEST_ARCH=aarch64 check_list keepassxc ''

for app in logcli terraform; do
    TEST_DISTRO=nixos check_list "$app" 'postman|packer'
done
TEST_DISTRO=nixos TEST_ARCH=aarch64 check_list logcli 'packer'

TEST_DISTRO=nixos TEST_ARCH=aarch64 "$repo/getapp" install logcli -v 3.5.0 --dry-run |
    grep -F 'https://github.com/grafana/loki/releases/download/v3.5.0/logcli-linux-arm64.zip' > /dev/null
TEST_DISTRO=nixos TEST_ARCH=aarch64 "$repo/getapp" install slacky -v 1.2.0 --dry-run |
    grep -F 'https://github.com/andirsun/Slacky/releases/download/v1.2.0/Slacky-1.2.0-arm64.AppImage' > /dev/null
TEST_DISTRO=nixos TEST_ARCH=aarch64 "$repo/getapp" install ferdium -v 7.2.3 --dry-run |
    grep -F 'https://github.com/ferdium/ferdium-app/releases/download/v7.2.3/Ferdium-linux-7.2.3-arm64.deb' > /dev/null
TEST_DISTRO=nixos TEST_ARCH=aarch64 "$repo/getapp" install winbox -v 4.5 --dry-run |
    grep -F 'https://download.mikrotik.com/routeros/winbox/4.5/WinBox_Linux.zip' > /dev/null
TEST_DISTRO=nixos TEST_ARCH=aarch64 "$repo/getapp" install 1password --dry-run |
    grep -F 'https://downloads.1password.com/linux/tar/stable/aarch64/1password-latest.tar.gz' > /dev/null
TEST_DISTRO=nixos TEST_ARCH=aarch64 "$repo/getapp" update terraform -v 1.8.0 --dry-run |
    grep -F 'https://releases.hashicorp.com/terraform/1.8.0/terraform_1.8.0_linux_arm64.zip' > /dev/null
for app in pritunl-client pritunl-desktop; do
    preview=$(TEST_DISTRO=nixos "$repo/getapp" install "$app" -v 1.4.4823.50 --dry-run)
    grep -Fq 'Set system profile /nix/var/nix/profiles/pritunl-client' <<< "$preview"
    grep -Fq -- '-1-x86_64.pkg.tar.zst' <<< "$preview"
    preview=$(TEST_DISTRO=nixos TEST_ARCH=aarch64 "$repo/getapp" install "$app" -v 1.4.4823.50 --dry-run)
    grep -Fq 'https://github.com/pritunl/pritunl-client/archive/refs/tags/1.4.4823.50.tar.gz' <<< "$preview"
    TEST_DISTRO=nixos TEST_ARCH=aarch64 expect_failure "$repo/getapp" install "$app" -v 1.4.4791.77 --dry-run
    grep -Fq 'supports only version 1.4.4823.50' "$scratch/failure.log"
done
preview=$(TEST_DISTRO=nixos "$repo/getapp" update pritunl-client -v 1.4.4823.50 --dry-run)
grep -Fq 'start or restart pritunl-client.service' <<< "$preview"
expect_failure "$repo/getapp" install
test "$("$repo/getapp" install terraform -v 1.8.0 --dry-run)" = \
    "$("$repo/getapp" terraform -v 1.8.0 --dry-run)"

if command -v jq >/dev/null; then
    cat > "$scratch/mock-bin/curl" <<'EOF'
#!/usr/bin/env bash
api=https://api.github.com/repos/keepassxreboot/keepassxc/releases
[[ "${*: -1}" = "$api/latest" ]] || exit 1
base=https://github.com/keepassxreboot/keepassxc/releases/download/2.8.0
cat <<JSON
{"tag_name":"2.8.0","draft":false,"prerelease":false,"assets":[
  {"name":"KeePassXC-2.8.0-10-x86_64.AppImage","browser_download_url":"$base/KeePassXC-2.8.0-10-x86_64.AppImage"},
  {"name":"KeePassXC-2.8.0-9-x86_64.AppImage","browser_download_url":"$base/KeePassXC-2.8.0-9-x86_64.AppImage"},
  {"name":"KeePassXC-2.8.0-x86_64.AppImage","browser_download_url":"$base/KeePassXC-2.8.0-x86_64.AppImage"},
  {"name":"KeePassXC-2.8.0-1-aarch64.AppImage","browser_download_url":"$base/KeePassXC-2.8.0-1-aarch64.AppImage"}
]}
JSON
EOF
    chmod +x "$scratch/mock-bin/curl"
    TEST_DISTRO=nixos "$repo/getapp" install keepassxc --dry-run |
        grep -F '/2.8.0/KeePassXC-2.8.0-10-x86_64.AppImage' > /dev/null
    TEST_DISTRO=nixos TEST_ARCH=aarch64 "$repo/getapp" install keepassxc --dry-run |
        grep -F '/2.8.0/KeePassXC-2.8.0-1-aarch64.AppImage' > /dev/null
fi

if [ "$EUID" -eq 0 ]; then
    expect_failure "$repo/getapp" boosteroid
    grep -Fq 'as your regular user' "$scratch/failure.log"
    TEST_DISTRO=nixos expect_failure "$repo/getapp" uninstall terraform
    grep -Fq 'as your regular user' "$scratch/failure.log"
    TEST_DISTRO=nixos expect_failure "$repo/getapp" update keepassxc
    grep -Fq 'as your regular user' "$scratch/failure.log"
    test ! -e "$XDG_DATA_HOME"
    echo "Platform listing and root guard passed. Run as a regular user for install tests."
    exit 0
fi

# WinBox on ARM64 Linux: the same per-user FEX install on every distro.
if command -v python3 >/dev/null && command -v unzip >/dev/null; then
    export TEST_WINBOX_ZIP="$scratch/winbox.zip"
    mkdir -p "$scratch/winbox/assets/img"
    printf '#!/bin/sh\necho "WinBox $*"\n' > "$scratch/winbox/WinBox"
    touch "$scratch/winbox/assets/img/winbox.png"
    (cd "$scratch/winbox" && python3 -m zipfile -c "$TEST_WINBOX_ZIP" WinBox assets)
    winbox="$HOME/bin/winbox"
    winbox_launcher="$HOME/.local/bin/winbox"
    winbox_desktop="$XDG_DATA_HOME/applications/winbox.desktop"
    winbox_record="$XDG_DATA_HOME/getapp/packages/winbox"
    export TEST_ARCH=aarch64
    if [ ! -x /run/current-system/sw/bin/FEX ] && ! type -P FEX FEXInterpreter >/dev/null; then
        expect_failure "$repo/getapp" install winbox -v 4.4
        grep -Fq 'needs FEX' "$scratch/failure.log"
    fi
    printf '#!/bin/sh\nexec "$@"\n' > "$scratch/mock-bin/FEX"
    chmod +x "$scratch/mock-bin/FEX"
    expect_failure "$repo/getapp" install winbox -v 4.5
    grep -Fq 'SHA-256 mismatch' "$scratch/failure.log"
    test ! -e "$HOME/bin"

    for distro in native nixos; do
        export TEST_DISTRO="$distro"
        # Leftovers of a box64 install, and a version installed by hand.
        mkdir -p "$HOME/.local/bin" "${winbox_record%/*}" "${winbox}_4.0"
        ln -s "$scratch/missing-nix-package" "$winbox_record"
        ln -s "$winbox_record/bin/WinBox" "$winbox_launcher"

        "$repo/getapp" install winbox -v 4.3
        "$repo/getapp" update winbox -v 4.4
        test "$(readlink "$winbox")" = "${winbox}_4.4"
        test -x "$winbox/WinBox"
        test ! -L "$winbox_launcher"
        grep -Fq "/FEX\" \"$winbox/WinBox\"" "$winbox_desktop"
        grep -Fxq "Path=$winbox" "$winbox_desktop"
        test -f "$(sed -n 's/^Icon=//p' "$winbox_desktop")"
        if [ ! -x /run/current-system/sw/bin/FEX ]; then
            test "$("$winbox_launcher" "two words")" = 'WinBox two words'
        fi

        "$repo/getapp" uninstall winbox --dry-run > /dev/null
        test -x "$winbox/WinBox"
        "$repo/getapp" uninstall winbox
        for path in "$winbox" "${winbox}_4.3" "${winbox}_4.4" "$winbox_launcher" \
            "$winbox_desktop" "$winbox_record"; do
            test ! -e "$path"
            test ! -L "$path"
        done
        test -d "${winbox}_4.0"
    done
    export TEST_ARCH=x86_64 TEST_DISTRO=native
    rm -r "$HOME" "$XDG_DATA_HOME"
fi

current="$XDG_DATA_HOME/getapp/packages/boosteroid"
launcher="$HOME/.local/bin/boosteroid"
desktop="$XDG_DATA_HOME/applications/boosteroid.desktop"

expect_failure "$repo/getapp" boosteroid -v 1
TEST_ARCH=aarch64 expect_failure "$repo/getapp" boosteroid
"$repo/getapp" boosteroid --dry-run > /dev/null
test ! -e "$XDG_DATA_HOME"

cp "$pwd_binary" "$scratch/input/Boosteroid"
tar -cf "$TEST_ARCHIVE" -C "$scratch/input" ./Boosteroid
"$repo/getapp" install boosteroid
first=$(readlink -- "$current")
cmp "$pwd_binary" "$first/app/Boosteroid"
test "$(cd / && "$launcher")" = "$first/app"
test -f "$desktop"
test ! -L "$desktop"
test "$(stat -c %a -- "$desktop")" = 644
grep -Fxq "Exec=\"$launcher\"" "$desktop"
grep -Fxq 'Icon=applications-games' "$desktop"
read -r digest _ < <(sha256sum "$TEST_ARCHIVE")
test "$(cat "$current/archive.sha256")" = "$digest"
(cd "$current" && sha256sum --check executable.sha256)

# Repair both an old symlink and a missing menu entry without switching releases.
mv -- "$desktop" "$first/boosteroid.desktop"
ln -s -- "$current/boosteroid.desktop" "$desktop"
"$repo/getapp" update boosteroid
test "$(readlink -- "$current")" = "$first"
test -f "$desktop"
test ! -L "$desktop"
cmp "$desktop" "$first/boosteroid.desktop"
rm -- "$desktop"
"$repo/getapp" update boosteroid
test "$(readlink -- "$current")" = "$first"
test -f "$desktop"
test ! -L "$desktop"

TEST_DISTRO=nixos expect_failure "$repo/getapp" update boosteroid
grep -Fq 'Simulated Nix build failure' "$scratch/failure.log"
test "$(readlink -- "$current")" = "$first"

cp "$echo_binary" "$scratch/input/Boosteroid"
tar -cf "$TEST_ARCHIVE" -C "$scratch/input" Boosteroid
"$repo/getapp" update boosteroid &
update_one=$!
"$repo/getapp" update boosteroid &
update_two=$!
wait "$update_one"
wait "$update_two"
second=$(readlink -- "$current")
test "$second" != "$first"
test "$(readlink -- "$current/previous")" = "$first"
cmp "$echo_binary" "$second/app/Boosteroid"
test "$("$launcher" "two words" '100%')" = 'two words 100%'
test "$("$current/previous/bin/boosteroid")" = "$first/app"

# Bad updates leave the working client and its rollback target in place.
tar -cf "$TEST_ARCHIVE" -C "$scratch/input" Boosteroid Boosteroid
expect_failure "$repo/getapp" update boosteroid
tar -cf "$TEST_ARCHIVE" -C "$scratch/input" --transform='s|^|../|' Boosteroid
expect_failure "$repo/getapp" update boosteroid
tar -cf "$scratch/single.tar" -C "$scratch/input" Boosteroid
cat "$scratch/single.tar" "$scratch/single.tar" > "$TEST_ARCHIVE"
expect_failure "$repo/getapp" update boosteroid
rm "$scratch/input/Boosteroid"
ln -s "$echo_binary" "$scratch/input/Boosteroid"
tar -cf "$TEST_ARCHIVE" -C "$scratch/input" Boosteroid
expect_failure "$repo/getapp" update boosteroid
rm "$scratch/input/Boosteroid"
printf 'not an ELF executable\n' > "$scratch/input/Boosteroid"
tar -cf "$TEST_ARCHIVE" -C "$scratch/input" Boosteroid
expect_failure "$repo/getapp" update boosteroid
rm "$TEST_ARCHIVE"
expect_failure "$repo/getapp" update boosteroid
test "$(readlink -- "$current")" = "$second"
test "$(readlink -- "$current/previous")" = "$first"
releases=("${current}-releases"/release.*)
test "${#releases[@]}" -eq 2

# Simulate an existing NixOS release whose payload lived in the Nix store.
touch_binary=$(type -P touch)
cp "$touch_binary" "$scratch/input/Boosteroid"
tar -cf "$TEST_ARCHIVE" -C "$scratch/input" Boosteroid
export TEST_NIX_RUNTIME="$scratch/fhs"
mkdir -p "$TEST_NIX_RUNTIME/bin"
cat > "$TEST_NIX_RUNTIME/bin/boosteroid" <<'EOF'
#!/usr/bin/env bash
set -eu
cd -- "$1"
shift
exec ./Boosteroid "$@"
EOF
chmod +x "$TEST_NIX_RUNTIME/bin/boosteroid"
TEST_DISTRO=nixos "$repo/getapp" boosteroid
old_nixos=$(readlink -- "$current")
mv -- "$old_nixos/app" "$scratch/store-payload"
ln -s -- "$scratch/store-payload" "$old_nixos/app"

TEST_DISTRO=nixos "$repo/getapp" update boosteroid
new_nixos=$(readlink -- "$current")
test "$new_nixos" != "$old_nixos"
test "$(readlink -- "$new_nixos/previous")" = "$old_nixos"
test ! -L "$new_nixos/app"
(cd / && "$launcher" bstr_client.log "argument with spaces")
test -f "$new_nixos/app/bstr_client.log"
test -f "$new_nixos/app/argument with spaces"
test ! -e "$scratch/store-payload/bstr_client.log"
cmp "$touch_binary" "$new_nixos/app/Boosteroid"
TEST_DISTRO=nixos "$repo/getapp" update boosteroid
test "$(readlink -- "$current")" = "$new_nixos"

TEST_DISTRO=nixos "$repo/getapp" uninstall boosteroid --dry-run > "$scratch/preview"
grep -Fq "Remove ${current}-releases" "$scratch/preview"
test -L "$current"
test -d "${current}-releases"
TEST_DISTRO=nixos "$repo/getapp" uninstall boosteroid
test ! -L "$current"
test ! -d "${current}-releases"
test ! -L "$launcher"
test ! -e "$desktop"
test -x "$TEST_NIX_RUNTIME/bin/boosteroid"
test -x "$scratch/store-payload/Boosteroid"

packages="$XDG_DATA_HOME/getapp/packages"
ln -s "$scratch/missing-nix-package" "$packages/terraform"
ln -s "$packages/terraform/bin/terraform" "$HOME/.local/bin/terraform"
mkdir -p "$HOME/projects/terraform"
touch "$HOME/projects/terraform/main.tf"
TEST_DISTRO=nixos "$repo/getapp" uninstall terraform --dry-run > "$scratch/preview"
grep -Fq "Remove $packages/terraform" "$scratch/preview"
test -L "$packages/terraform"
test -L "$HOME/.local/bin/terraform"
TEST_DISTRO=nixos "$repo/getapp" uninstall terraform
test ! -L "$packages/terraform"
test ! -L "$HOME/.local/bin/terraform"
test -f "$HOME/projects/terraform/main.tf"

ln -s "$TEST_NIX_RUNTIME" "$packages/logcli"
ln -s "$pwd_binary" "$HOME/.local/bin/logcli"
TEST_DISTRO=nixos "$repo/getapp" uninstall logcli
test ! -L "$packages/logcli"
test "$(readlink "$HOME/.local/bin/logcli")" = "$pwd_binary"
TEST_DISTRO=nixos "$repo/getapp" uninstall logcli | grep -F 'No GetApps installation found' > /dev/null
expect_failure "$repo/getapp" uninstall
expect_failure "$repo/getapp" uninstall terraform -v 1.8.0

ln -s "$TEST_NIX_RUNTIME" "$packages/pritunl-desktop"
ln -s "$packages/pritunl-desktop/share/applications/pritunl-client-electron.desktop" \
    "$XDG_DATA_HOME/applications/pritunl-desktop.desktop"
TEST_DISTRO=nixos "$repo/getapp" uninstall pritunl-desktop
test ! -L "$XDG_DATA_HOME/applications/pritunl-desktop.desktop"

(
    cd "$repo"
    # shellcheck source=lib/common.sh
    source lib/common.sh
    # shellcheck source=lib/uninstall.sh
    source lib/uninstall.sh
    # shellcheck source=apps/code.sh
    source apps/code.sh
    OS=linux BACKEND=native APP=code DRY_RUN=false
    INSTALL_BASE="$scratch/opt" BIN_DIR="$scratch/bin" DESKTOP_DIR="$scratch/desktops"
    mkdir -p "$INSTALL_BASE"/{code_1.0,code_2.0,code_custom} "$BIN_DIR" "$DESKTOP_DIR"
    touch "$INSTALL_BASE/code_1.0/.getapp-installed"
    cp "$pwd_binary" "$INSTALL_BASE/code_custom/code"
    ln -s "$INSTALL_BASE/code_2.0" "$INSTALL_BASE/code"
    ln -s "$INSTALL_BASE/code/code" "$BIN_DIR/code"
    LIB_DIR="$repo/lib"
    cp "$LIB_DIR"/{code,visual-studio-code-url-handler}.desktop "$DESKTOP_DIR/"

    uninstall_app
    test ! -L "$BIN_DIR/code"
    test ! -L "$INSTALL_BASE/code"
    test ! -d "$INSTALL_BASE/code_1.0"
    test ! -d "$INSTALL_BASE/code_2.0"
    test -x "$INSTALL_BASE/code_custom/code"
    test ! -e "$DESKTOP_DIR/code.desktop"
    test ! -e "$DESKTOP_DIR/visual-studio-code-url-handler.desktop"
)
(
    cd "$repo"
    # shellcheck source=lib/common.sh
    source lib/common.sh
    # shellcheck source=lib/nixos.sh
    source lib/nixos.sh
    # shellcheck source=apps/pritunl-client.sh
    source apps/pritunl-client.sh
    DRY_RUN=false
    built=/nix/store/fake-pritunl-client
    profile=/nix/var/nix/profiles/pritunl-client
    launcher="$scratch/pritunl-client"
    loaded=loaded active=false profile_target='' valid_daemon=true starts=true
    actions="$scratch/pritunl-actions"
    : > "$actions"

    readlink() {
        case "$*" in
            "-e -- $launcher") printf '%s\n' "$built" ;;
            "-e -- $profile") [ -n "$profile_target" ] && printf '%s\n' "$profile_target" ;;
            *) return 1 ;;
        esac
    }
    test() {
        if [ "$*" = "-x $built/bin/pritunl-client-service" ]; then
            [ "$valid_daemon" = true ]
        else
            builtin test "$@"
        fi
    }
    systemctl() {
        case "$*" in
            "show --property=LoadState --value pritunl-client.service")
                printf '%s\n' "$loaded"
                [ "$loaded" != not-found ]
                ;;
            "is-active --quiet pritunl-client.service") [ "$active" = true ] ;;
            *) return 1 ;;
        esac
    }
    sudo() {
        case "$*" in
            "nix-env --profile $profile --set $built") profile_target="$built" ;;
            "systemctl restart pritunl-client.service"|"systemctl start pritunl-client.service") active="$starts" ;;
            *) return 1 ;;
        esac
        printf '%s\n' "$*" >> "$actions"
    }

    loaded=not-found
    post_install_nixos "$launcher"
    test ! -s "$actions"
    loaded=loaded
    if (valid_daemon=false; post_install_nixos "$launcher") > "$scratch/pritunl-error" 2>&1; then
        echo "Expected activation failure with a missing daemon" >&2
        exit 1
    fi
    test ! -s "$actions"
    post_install_nixos "$launcher"
    grep -Fxq "nix-env --profile $profile --set $built" "$actions"
    grep -Fxq 'systemctl restart pritunl-client.service' "$actions"
    : > "$actions"
    post_install_nixos "$launcher"
    test ! -s "$actions"
    active=false
    post_install_nixos "$launcher"
    test "$(cat "$actions")" = 'systemctl start pritunl-client.service'
    if (active=false; starts=false; post_install_nixos "$launcher") > "$scratch/pritunl-error" 2>&1; then
        echo "Expected activation failure when systemd skips the unit" >&2
        exit 1
    fi
    grep -Fq 'pritunl-client.service is inactive' "$scratch/pritunl-error"
)
echo "GetApps platform, Boosteroid install/update, Pritunl activation, and uninstall tests passed."
