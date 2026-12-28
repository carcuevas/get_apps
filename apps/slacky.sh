# shellcheck shell=bash
# shellcheck disable=SC2034 # App configuration is read by getapp.
PKG=slacky
EXEC_FILE=slacky.AppImage
ARCHIVE_FORMAT=appimage
NEEDS_DESKTOP=true
NEEDS_CHROME_SANDBOX=false
NIXOS_EXEC_FILE=slacky
NIXOS_ARM64=true

get_latest() { gh_latest andirsun Slacky; }

# Linux ARM64 only — only an arm64 AppImage/deb/rpm are published
url_linux_arm64() { echo "https://github.com/andirsun/Slacky/releases/download/v${VERSION}/Slacky-${VERSION}-arm64.AppImage"; }

# NixOS: check the AppImage against the SHA-256 GitHub records for the release asset.
verify_pinned_download() {
    local archive="$1" digest
    command -v jq &>/dev/null || die "jq is required to verify the Slacky AppImage."
    digest=$(curl -fsSL "https://api.github.com/repos/andirsun/Slacky/releases/tags/v${VERSION}" \
        | jq -er --arg asset "${archive##*/}" '.assets[] | select(.name == $asset) | .digest') \
        || die "Could not read the upstream Slacky checksum."
    [[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]] || die "Invalid upstream Slacky checksum."
    verify_sha256 "$archive" "${digest#sha256:}"
}
