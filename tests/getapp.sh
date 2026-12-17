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

check_list boosteroid 'pritunl-client|pritunl-desktop|slacky'
TEST_DISTRO=nixos check_list pritunl-desktop 'postman|localsend|packer'
TEST_DISTRO=nixos check_list boosteroid 'slacky'
TEST_ARCH=aarch64 check_list slacky 'boosteroid|pritunl-desktop|postman'
TEST_DISTRO=nixos TEST_ARCH=aarch64 check_list '' 'boosteroid|winbox|pritunl-desktop|slacky'
TEST_OS=Darwin TEST_ARCH=arm64 check_list winbox 'boosteroid|brave|pritunl-client'

if [ "$EUID" -eq 0 ]; then
    expect_failure "$repo/getapp" boosteroid
    grep -Fq 'as your regular user' "$scratch/failure.log"
    test ! -e "$XDG_DATA_HOME"
    echo "Platform listing and root guard passed. Run as a regular user for install tests."
    exit 0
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
"$repo/getapp" boosteroid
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
echo "GetApps platform listing and Boosteroid install/update tests passed."
