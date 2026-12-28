PKG=pritunl-desktop
APP_BACKEND=nixos
NIXOS_ARM64=true
NIXOS_EXEC_FILE=pritunl-desktop
NIXOS_DESKTOP_FILE=pritunl-client-electron.desktop
NEEDS_DESKTOP=true

url_linux_amd64() {
    [[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || die "Invalid Pritunl Desktop version: $VERSION"
    echo "https://github.com/pritunl/pritunl-client/releases/download/${VERSION}/pritunl-client-electron-${VERSION}-1-x86_64.pkg.tar.zst"
}

url_linux_arm64() {
    pritunl_source_url
}

verify_pinned_download() {
    local archive="$1" digest
    if [ "$ARCH" = arm64 ]; then
        verify_pritunl_source "$archive"
        return
    fi
    if [ "$VERSION" = 1.4.4823.50 ]; then
        verify_sha256 "$archive" 202587fe4e8d06955bef9a663efaa2a4037aef8e6c74c38548e20388c520b800
        return
    fi

    command -v jq &>/dev/null || die "jq is required to verify the Pritunl Desktop release."
    digest=$(curl -fsSL "https://api.github.com/repos/pritunl/pritunl-client/releases/tags/${VERSION}" \
        | jq -er --arg asset "${archive##*/}" '.assets[] | select(.name == $asset) | .digest') \
        || die "Could not read the upstream Pritunl Desktop checksum."
    [[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]] || die "Invalid upstream Pritunl Desktop checksum."
    verify_sha256 "$archive" "${digest#sha256:}"
}

post_install_nixos() {
    activate_pritunl_service "$1"
}
