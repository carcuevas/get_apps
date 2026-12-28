PKG=1password
EXEC_FILE=1password
ARCHIVE_FORMAT=tar.gz
VERSIONED=false      # URL always fetches latest; no version pinning supported
NEEDS_DESKTOP=true
NEEDS_CHROME_SANDBOX=true
NIXOS_EXEC_FILE=1password
NIXOS_ARM64=true

# No get_latest — URL is always the latest build
url_linux_amd64() {
    if [ "$BACKEND" = nixos ]; then
        [ -z "$VERSION" ] || die "GetApps installs the latest stable 1Password on NixOS. Omit -v."
        echo "https://downloads.1password.com/linux/tar/stable/x86_64/1password-latest.tar.gz"
    else
        echo "https://downloads.1password.com/linux/tar/beta/x86_64/1password-latest.tar.gz"
    fi
}
url_linux_arm64() {
    if [ "$BACKEND" = nixos ]; then
        [ -z "$VERSION" ] || die "GetApps installs the latest stable 1Password on NixOS. Omit -v."
        echo "https://downloads.1password.com/linux/tar/stable/aarch64/1password-latest.tar.gz"
    else
        echo "https://downloads.1password.com/linux/tar/beta/aarch64/1password-latest.tar.gz"
    fi
}
# macOS: pkg/zip installer — TODO

verify_pinned_download() {
    local archive="$1" url="$2" keyring="${1%/*}/gnupg"
    local fingerprint=3FEF9748469ADBE15DA7CA80AC2D62742012EA22
    command -v gpg &>/dev/null || die "GnuPG 2.4.1 or newer is required to verify 1Password."
    mkdir -m 700 "$keyring"
    download "https://downloads.1password.com/linux/keys/1password.asc" "${archive}.asc"
    download "${url}.sig" "${archive}.sig"
    gpg --homedir "$keyring" --batch --import "${archive}.asc" \
        || die "Could not import the 1Password signing key."
    gpg --homedir "$keyring" --batch --no-auto-key-retrieve --assert-signer "$fingerprint" \
        --verify "${archive}.sig" "$archive" \
        || die "Could not verify the 1Password release signature."
}
