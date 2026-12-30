# shellcheck shell=bash
# shellcheck disable=SC2034 # App configuration is read by getapp.
PKG=kitty
MACOS_APP=kitty.app
MACOS_LINKS="Contents/MacOS/kitty Contents/MacOS/kitten"

get_latest() { gh_latest kovidgoyal kitty; }

# One DMG for Intel and Apple Silicon
url_macos_amd64() { echo "https://github.com/kovidgoyal/kitty/releases/download/v${VERSION}/kitty-${VERSION}.dmg"; }
url_macos_arm64() { url_macos_amd64; }

verify_pinned_download() { verify_github_digest "$1" kovidgoyal/kitty "v${VERSION}"; }
