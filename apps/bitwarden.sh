PKG=bitwarden
EXEC_FILE=bitwarden
ARCHIVE_FORMAT=tar.gz
VERSIONED=false           # both archs install unversioned to /opt/bitwarden
NEEDS_DESKTOP=true
NEEDS_CHROME_SANDBOX=true
NIXOS_EXEC_FILE=bitwarden
NIXOS_ARM64=true

get_latest() {
    curl -fsSL "https://api.github.com/repos/bitwarden/clients/releases?per_page=20" \
        | awk -F '"' '/"tag_name": "desktop-v/ && !found {
            sub(/^desktop-v/, "", $4)
            print $4
            found = 1
        }'
}

url_linux_amd64() {
    local release="https://github.com/bitwarden/clients/releases/download/desktop-v${VERSION}"
    if [ "$BACKEND" = nixos ]; then
        echo "${release}/bit-Bitwarden-${VERSION}-x86_64.AppImage"
    else
        echo "${release}/bit-bitwarden_${VERSION}_x64.tar.gz"
    fi
}
url_linux_arm64() { echo "https://github.com/bitwarden/clients/releases/download/desktop-v${VERSION}/bit-bitwarden_${VERSION}_arm64.tar.gz"; }
# macOS: DMG available from vault.bitwarden.com — TODO

verify_pinned_download() {
    local archive="$1" digest
    command -v jq &>/dev/null || die "jq is required to verify the Bitwarden download."
    digest=$(curl -fsSL "https://api.github.com/repos/bitwarden/clients/releases/tags/desktop-v${VERSION}" \
        | jq -er --arg asset "${archive##*/}" '.assets[] | select(.name == $asset) | .digest') \
        || die "Could not read the upstream Bitwarden checksum."
    [[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]] || die "Invalid upstream Bitwarden checksum."
    verify_sha256 "$archive" "${digest#sha256:}"
}

# The tar.gz extracts flat (binary + chrome-sandbox at top level plus a
# resources/ dir) — the generic "single subdir" fallback in common.sh would
# only pick up resources/, so just flatten everything into DEST_DIR.
post_extract() {
    local extract_dir="$1" dest_dir="$2"
    rm -rf "$dest_dir"
    mkdir -p "$dest_dir"
    mv "${extract_dir}"/* "$dest_dir"/
}
