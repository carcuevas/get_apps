# shellcheck shell=bash
# shellcheck disable=SC2034 # App configuration is read by getapp.
PKG=keepassxc
APP_BACKEND=nixos
VERSIONED=false
NEEDS_DESKTOP=true
NIXOS_EXEC_FILE=keepassxc
NIXOS_DESKTOP_FILE=org.keepassxc.KeePassXC.desktop
NIXOS_DESKTOP_ID=$NIXOS_DESKTOP_FILE
NIXOS_ARM64=true

keepassxc_release() {
    if ! command -v curl &>/dev/null || ! command -v jq &>/dev/null; then
        die "curl and jq are required to discover KeePassXC releases."
    fi
    curl -fsS -- "https://api.github.com/repos/keepassxreboot/keepassxc/releases/$1"
}

keepassxc_url() {
    local arch="$1" url
    [ "$EUID" -ne 0 ] || [ "$DRY_RUN" = true ] || die "Run getapp as your regular user on NixOS."
    [ -z "$VERSION" ] || die "GetApps installs the latest stable KeePassXC. Omit -v."
    url=$(keepassxc_release latest | jq -er --arg arch "$arch" '
        select(.draft == false and .prerelease == false)
        | .tag_name as $tag
        | select($tag | test("^v?[0-9]+\\.[0-9]+\\.[0-9]+$"))
        | ($tag | ltrimstr("v")) as $version
        | ("^KeePassXC-" + ($version | split(".") | join("\\.")) + "(?:-(?<revision>[0-9]+))?-" + $arch + "\\.AppImage$") as $pattern
        | [.assets[] | . as $asset | (.name | capture($pattern)) as $match
           | {asset: $asset, revision: ($match.revision // "0" | tonumber)}]
        | max_by(.revision).asset
        | select(.name != null)
        | ("https://github.com/keepassxreboot/keepassxc/releases/download/" + $tag + "/" + .name) as $url
        | select(.browser_download_url == $url)
        | $url
    ') || die "Could not find the official stable KeePassXC AppImage for ${arch}."
    printf '%s\n' "$url"
}

url_linux_amd64() { keepassxc_url x86_64; }
url_linux_arm64() { keepassxc_url aarch64; }

verify_pinned_download() {
    local archive="$1" url="$2" name="${1##*/}"
    local tag="${2%/*}" release metadata api_digest has_digest checksum
    local keyring="${1%/*}/gnupg"
    local fingerprint=BF5A669F2272CF4324C1FDA8CFB4C2166397D0D2
    command -v gpg &>/dev/null || die "GnuPG 2.4.1 or newer is required to verify KeePassXC."

    tag=${tag##*/}
    release=$(keepassxc_release "tags/${tag}") || die "Could not read the KeePassXC release metadata."
    metadata=$(jq -er --arg tag "$tag" --arg name "$name" --arg url "$url" '
        select(.tag_name == $tag and .draft == false and .prerelease == false)
        | .assets as $assets
        | ($assets[] | select(.name == $name and .browser_download_url == $url)) as $image
        | select(any($assets[]; .name == ($name + ".sig") and .browser_download_url == ($url + ".sig")))
        | [$image.digest // "", any($assets[]; .name == ($name + ".DIGEST"))]
        | join(" ")
    ' <<< "$release") || die "Could not find official KeePassXC verification assets."
    api_digest=${metadata%% *}
    has_digest=${metadata#* }

    mkdir -m 700 "$keyring"
    local gpg_options=(--no-options --homedir "$keyring" --batch --no-autostart --no-auto-key-retrieve)
    download "https://raw.githubusercontent.com/keepassxreboot/keepassxc-org/main/static/keepassxc_master_signing_key.asc" "${archive}.asc"
    download "${url}.sig" "${archive}.sig"
    gpg "${gpg_options[@]}" --import "${archive}.asc" \
        || die "Could not import the KeePassXC signing key."
    gpg "${gpg_options[@]}" --assert-signer "$fingerprint" --verify "${archive}.sig" "$archive" \
        || die "Could not verify the KeePassXC release signature."

    if [ -n "$api_digest" ]; then
        [[ "$api_digest" =~ ^sha256:[a-f0-9]{64}$ ]] || die "Invalid GitHub KeePassXC checksum."
        verify_sha256 "$archive" "${api_digest#sha256:}"
    fi
    if [ "$has_digest" = true ]; then
        download "${url}.DIGEST" "${archive}.DIGEST"
        checksum=$(<"${archive}.DIGEST")
        local checksum_pattern='^([[:xdigit:]]{64})[[:blank:]]+\*?([^[:space:]]+)$'
        [[ "$checksum" =~ $checksum_pattern && "${BASH_REMATCH[2]}" = "$name" ]] \
            || die "Invalid KeePassXC checksum file."
        verify_sha256 "$archive" "${BASH_REMATCH[1],,}"
    fi

    VERSION=${name#KeePassXC-}
    VERSION=${VERSION%-*.AppImage}
}
