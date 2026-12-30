#!/usr/bin/env bash
# macOS install, update, and uninstall tests. They mock the macOS tools, so they
# run anywhere. Keep them compatible with bash 3.2.
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf -- "${scratch:?}"' EXIT
export HOME="$scratch/user home" TEST_ARCH=arm64 FIXTURES="$scratch/fixtures"
unset XDG_DATA_HOME
mkdir -p "$HOME" "$scratch/bin" "$FIXTURES"
export PATH="$scratch/bin:$PATH"
packages="$HOME/.local/share/getapp/packages" bin="$HOME/.local/bin" apps="$HOME/Applications"

cat > "$scratch/bin/uname" <<'MOCK'
#!/usr/bin/env bash
if [ "$1" = -s ]; then echo Darwin; else echo "$TEST_ARCH"; fi
MOCK
# Every download is a text file holding its own URL.
cat > "$scratch/bin/wget" <<'MOCK'
#!/usr/bin/env bash
while [ "$1" != -O ]; do shift; done
echo "$3" > "$2"
MOCK
cat > "$scratch/bin/curl" <<'MOCK'
#!/usr/bin/env bash
case "$*" in
    */releases/latest) echo '  "tag_name": "v2.0",' ;;
    */releases/tags/*) cat "$FIXTURES/release.json" ;;
    *) exit 1 ;;
esac
MOCK
cat > "$scratch/bin/hdiutil" <<'MOCK'
#!/usr/bin/env bash
echo "$1" >> "$FIXTURES/hdiutil.log"
if [ "$1" = attach ]; then
    while [ "$1" != -mountpoint ]; do shift; done
    cp -R "$FIXTURES/image/." "$2/"
else
    while [ $# -gt 1 ]; do shift; done
    find "$1" -mindepth 1 -delete
fi
MOCK
cat > "$scratch/bin/ditto" <<'MOCK'
#!/usr/bin/env bash
cp -R "$1" "$2"
MOCK
cat > "$scratch/bin/flock" <<'MOCK'
#!/usr/bin/env bash
echo "flock does not exist on macOS" >&2
exit 1
MOCK
cat > "$scratch/bin/unzip" <<'MOCK'
#!/usr/bin/env bash
while [ $# -gt 1 ]; do shift; done
printf '#!/bin/sh\necho terraform\n' > "$1/terraform"
chmod +x "$1/terraform"
MOCK
chmod +x "$scratch/bin/"*

for binary in kitty.app/Contents/MacOS/kitty kitty.app/Contents/MacOS/kitten \
    Ferdium.app/Contents/MacOS/Ferdium WinBox.app/Contents/MacOS/WinBox; do
    mkdir -p "$FIXTURES/image/$(dirname "$binary")"
    printf '#!/bin/sh\necho "%s"\n' "${binary##*/}" > "$FIXTURES/image/$binary"
    chmod +x "$FIXTURES/image/$binary"
done

fail() { echo "FAIL: $*" >&2; exit 1; }
expect_failure() {
    if "$@" > "$scratch/log" 2>&1; then fail "expected failure: $*"; fi
}
expect_log() { grep -Fq -- "$1" "$scratch/log" || { cat "$scratch/log"; fail "missing output: $1"; }; }
# release_json <url> [digest]
release_json() {
    local digest="${2:-}"
    if [ -z "$digest" ]; then
        digest=$(echo "$1" | sha256sum)
        digest=${digest%% *}
    fi
    printf '      "name": "other.dmg",\n      "digest": "sha256:0",\n      "name": "%s",\n      "digest": "sha256:%s",\n' \
        "${1##*/}" "$digest" > "$FIXTURES/release.json"
}
no_leftovers() {
    [ -z "$(find "$apps" -name '.getapp.*')" ] || fail "temporary files left in $apps"
}

for TEST_ARCH in arm64 x86_64; do
    list=$("$repo/getapp" list | sed -n 's/^  - //p' | tr '\n' ' ')
    [ "$list" = "ferdium kitty logcli packer terraform winbox " ] || fail "macOS list: $list"
done
"$repo/getapp" install ferdium -v 7.2.3 --dry-run > "$scratch/log"
expect_log 'Ferdium-mac-7.2.3-x64.dmg'
TEST_ARCH=arm64
"$repo/getapp" install ferdium -v 7.2.3 --dry-run > "$scratch/log"
expect_log 'Ferdium-mac-7.2.3-arm64.dmg'
[ ! -e "$apps" ] || fail "dry run wrote files"

kitty=https://github.com/kovidgoyal/kitty/releases/download
release_json "$kitty/v1.0/kitty-1.0.dmg" "$(printf '%064d' 0)"
expect_failure "$repo/getapp" install kitty -v 1.0
expect_log 'SHA-256 mismatch'
[ ! -e "$apps/kitty.app" ] || fail "installed a bad download"
no_leftovers

release_json "$kitty/v1.0/kitty-1.0.dmg"
"$repo/getapp" install kitty -v 1.0 > "$scratch/log"
expect_log 'to your PATH'
[ "$("$bin/kitty") $("$bin/kitten")" = "kitty kitten" ] || fail "kitty links"
grep -Fxq detach "$FIXTURES/hdiutil.log" || fail "DMG still mounted"
no_leftovers

# Updating everything touches installed apps only and replaces the bundle.
touch "$apps/kitty.app/stale"
release_json "$kitty/v2.0/kitty-2.0.dmg"
"$repo/getapp" update > "$scratch/log"
[ ! -e "$apps/kitty.app/stale" ] || fail "update kept the old bundle"
[ "$(cat "$packages/kitty/.getapp-installed")" = 2.0 ] || fail "update version"
[ "$(ls "$apps")" = kitty.app ] || fail "update installed other apps"

# A failed update keeps the working version.
release_json "$kitty/v3.0/kitty-3.0.dmg"
mv "$FIXTURES/image/kitty.app" "$FIXTURES/kitty.app"
expect_failure "$repo/getapp" update kitty -v 3.0
expect_log 'No kitty.app in'
mv "$FIXTURES/kitty.app" "$FIXTURES/image/kitty.app"
[ "$("$bin/kitty")" = kitty ] || fail "failed update broke kitty"
no_leftovers

"$repo/getapp" install winbox -v 4.4 > /dev/null
# shellcheck disable=SC2016 # The launcher expands HOME itself.
grep -Fq 'open -a "$HOME/Applications/WinBox.app"' "$bin/winbox" || fail "winbox launcher"

# Leave a bundle alone when GetApps did not install it.
mkdir "$apps/Ferdium.app"
release_json https://github.com/ferdium/ferdium-app/releases/download/v7.2.3/Ferdium-mac-7.2.3-arm64.dmg
expect_failure "$repo/getapp" install ferdium -v 7.2.3
expect_log 'was not installed by GetApps'
"$repo/getapp" uninstall ferdium > "$scratch/log"
expect_log 'No GetApps installation found'
rmdir "$apps/Ferdium.app" || fail "changed a foreign bundle"
"$repo/getapp" install ferdium -v 7.2.3 > /dev/null
[ -x "$bin/ferdium" ] || fail "ferdium launcher"

# Command-line tools use the generic install with per-user paths.
"$repo/getapp" install terraform -v 1.8.0 > /dev/null
[ "$("$bin/terraform")" = terraform ] || fail "terraform link"
[ "$(readlink "$packages/terraform")" = "$packages/terraform_1.8.0" ] || fail "terraform package"

"$repo/getapp" uninstall kitty --dry-run > /dev/null
[ -d "$apps/kitty.app" ] || fail "uninstall dry run removed kitty"
for app in kitty winbox ferdium terraform; do
    "$repo/getapp" uninstall "$app" > /dev/null
done
left=$(find "$apps" "$bin" "$packages" -mindepth 1)
[ -z "$left" ] || fail "uninstall left files: $left"
echo "macOS tests passed."
