PKG=ferdium
EXEC_FILE=ferdium
ARCHIVE_FORMAT=appimage   # default for amd64; arm64 URL ends in .deb and is auto-detected
NEEDS_DESKTOP=true
NEEDS_CHROME_SANDBOX=true # only present in the arm64 .deb layout; skipped for the amd64 AppImage
NIXOS_EXEC_FILE=ferdium
NIXOS_ARM64=true
MACOS_APP=Ferdium.app

verify_pinned_download() {
    if [ "$OS" = macos ]; then
        verify_github_digest "$1" ferdium/ferdium-app "v${VERSION}"
        return
    fi
    [ "$VERSION" = 7.2.3 ] || return 0
    case "${1##*/}" in
        *-x86_64.AppImage) verify_sha256 "$1" 84775fd48a66ecf36457bec63ed7146f34314fe795075f75b9682e81109ee97b ;;
        *-arm64.deb)       verify_sha256 "$1" e979ee4aa1ce2710144531967e2e10501bf889cb4b9a3789028cab3e0fa8f818 ;;
    esac
}

get_latest() { gh_latest ferdium ferdium-app; }

url_linux_amd64() { echo "https://github.com/ferdium/ferdium-app/releases/download/v${VERSION}/Ferdium-linux-Portable-${VERSION}-x86_64.AppImage"; }
# No arm64 AppImage build is published — only a .deb, so we extract that instead.
url_linux_arm64() { echo "https://github.com/ferdium/ferdium-app/releases/download/v${VERSION}/Ferdium-linux-${VERSION}-arm64.deb"; }
url_macos_amd64() { echo "https://github.com/ferdium/ferdium-app/releases/download/v${VERSION}/Ferdium-mac-${VERSION}-x64.dmg"; }
url_macos_arm64() { echo "https://github.com/ferdium/ferdium-app/releases/download/v${VERSION}/Ferdium-mac-${VERSION}-arm64.dmg"; }

# The .deb's data.tar.* contains the app under ./opt/Ferdium — pull that out
# and use it directly as DEST_DIR (only reached for the deb/arm64 path).
post_extract() {
    local extract_dir="$1" dest_dir="$2"
    rm -rf "$dest_dir"
    mv "${extract_dir}/opt/Ferdium" "$dest_dir"
}
