PKG=bitwarden
EXEC_FILE=bitwarden
ARCHIVE_FORMAT=tar.gz
VERSIONED=false           # both archs install unversioned to /opt/bitwarden
NEEDS_DESKTOP=true
NEEDS_CHROME_SANDBOX=true

# Both archs download the tar.gz from GitHub releases, so fetch the current
# desktop release tag to build the URL.
get_latest() {
    curl -s "https://api.github.com/repos/bitwarden/clients/releases?per_page=20" \
        | grep '"tag_name": "desktop-v' | head -1 | sed -E 's/.*"desktop-v([^"]+)".*/\1/'
}

url_linux_amd64() { echo "https://github.com/bitwarden/clients/releases/download/desktop-v${VERSION}/bit-bitwarden_${VERSION}_x64.tar.gz"; }
url_linux_arm64() { echo "https://github.com/bitwarden/clients/releases/download/desktop-v${VERSION}/bit-bitwarden_${VERSION}_arm64.tar.gz"; }
# macOS: DMG available from vault.bitwarden.com — TODO

# The tar.gz extracts flat (binary + chrome-sandbox at top level plus a
# resources/ dir) — the generic "single subdir" fallback in common.sh would
# only pick up resources/, so just flatten everything into DEST_DIR.
post_extract() {
    local extract_dir="$1" dest_dir="$2"
    rm -rf "$dest_dir"
    mkdir -p "$dest_dir"
    mv "${extract_dir}"/* "$dest_dir"/
}
