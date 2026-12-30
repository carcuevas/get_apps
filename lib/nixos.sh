# shellcheck shell=bash
# NixOS installs use the same vendor URLs as native installs.

verify_sha256() {
    local file="$1" expected="$2" actual
    # Compare here: the --check options differ between GNU and macOS tools.
    if command -v sha256sum &>/dev/null; then
        actual=$(sha256sum < "$file")
    else
        actual=$(shasum -a 256 < "$file")
    fi
    [ "${actual%% *}" = "$expected" ] || die "SHA-256 mismatch for $(basename "$file")."
}

# Escape a path for use inside a double-quoted Exec argument.
desktop_exec_escape() {
    local value="$1"
    # Desktop entries unescape values before parsing the quoted Exec argument.
    value=${value//\\/\\\\\\\\}
    value=${value//\"/\\\\\"}
    value=${value//\$/\\\\\$}
    value=${value//\`/\\\\\`}
    printf '%s\n' "${value//%/%%}"
}

write_user_desktop_entry() {
    local executable line arguments
    executable=$(desktop_exec_escape "$1")

    while IFS= read -r line; do
        case "$line" in
            "Exec=/usr/local/bin/${PKG}"*)
                arguments=${line#"Exec=/usr/local/bin/${PKG}"}
                # The NixOS launchers use Chromium's user namespace sandbox.
                if [ "$BACKEND" = nixos ]; then
                    case "$arguments" in
                        " --no-sandbox"|" --no-sandbox "*) arguments=${arguments# --no-sandbox} ;;
                    esac
                fi
                printf 'Exec="%s"%s\n' "$executable" "$arguments"
                ;;
            Icon=/*) printf 'Icon=getapp-%s\n' "$PKG" ;;
            *) printf '%s\n' "$line" ;;
        esac
    done < "${LIB_DIR}/${PKG}.desktop"
}

build_nixos_package() {
    local payload="$1" out_link="$2"
    nix --extra-experimental-features 'nix-command flakes' build \
        --option flake-registry "" \
        --impure --file "${SCRIPT_DIR}/nix/package.nix" \
        --argstr nixpkgs "${GETAPP_NIXPKGS:-flake:nixpkgs}" \
        --argstr app "$PKG" --argstr version "${VERSION:-latest}" --argstr archive "$payload" \
        --out-link "$out_link"
}

# Upstream publishes no ARM64 Linux binaries, so ARM64 builds the tagged source.
# A new version needs its checksum here and its Go vendor hashes in
# nix/pritunl-client.nix.
pritunl_source_url() {
    [ "$VERSION" = 1.4.4823.50 ] \
        || die "ARM64 builds Pritunl from source and supports only version 1.4.4823.50."
    echo "https://github.com/pritunl/pritunl-client/archive/refs/tags/${VERSION}.tar.gz"
}

verify_pritunl_source() {
    verify_sha256 "$1" 3ee7df647cd9dd1690bdacc1a7d0d42f6f5034f62fcc2bb3b3d55d00f22806ce
}

activate_pritunl_service() {
    local package_link="$1" profile=/nix/var/nix/profiles/pritunl-client
    local service=pritunl-client.service package current load_state

    if [ "$DRY_RUN" = true ]; then
        dlog "Set system profile ${profile} and start or restart ${service} if the unit exists (sudo)."
        return
    fi

    if ! load_state=$(systemctl show --property=LoadState --value "$service") && [ "$load_state" != not-found ]; then
        die "Could not check the system unit ${service}."
    fi
    case "$load_state" in
        not-found)
            log "The NixOS VPN module must provide ${service}. Rerun this command after adding the unit."
            return
            ;;
        loaded) ;;
        *) die "Cannot activate ${service} (systemd load state: ${load_state})." ;;
    esac

    package=$(readlink -e -- "$package_link") || die "Could not resolve the built Pritunl package."
    if [[ "$package" != /nix/store/* ]] || ! test -x "$package/bin/pritunl-client-service"; then
        die "The built Pritunl package must contain an executable pritunl-client-service in the Nix store."
    fi

    current=$(readlink -e -- "$profile") || current=""
    if [ "$current" != "$package" ]; then
        log "Updating the system Pritunl profile and restarting ${service}. Active tunnels may disconnect."
        sudo nix-env --profile "$profile" --set "$package" \
            || die "Could not set the system Pritunl profile."
        sudo systemctl restart "$service" || die "Could not restart ${service}."
    elif ! systemctl is-active --quiet "$service"; then
        sudo systemctl start "$service" || die "Could not start ${service}."
    fi
    systemctl is-active --quiet "$service" \
        || die "${service} is inactive. Check sudo journalctl -u ${service} -b."
    log "${service} is active."
}

install_nixos() (
    local url="$1" package_link="${INSTALL_BASE}/${PKG}"
    local desktop_file="${DESKTOP_DIR}/${NIXOS_DESKTOP_ID:-${PKG}.desktop}"
    local icon_dir="${DATA_HOME}/icons/hicolor/256x256/apps"

    if [ "$DRY_RUN" = true ]; then
        log "NixOS/${ARCH} · ${APP} ${VERSION:-latest}"
        dlog "Vendor download: ${url}"
        dlog "Build Nix package: ${package_link}"
        dlog "Launcher: ${BIN_DIR}/${PKG}"
        if [ "${NEEDS_DESKTOP:-false}" = true ]; then
            dlog "Desktop: ${desktop_file}"
        fi
        if declare -f post_install_nixos &>/dev/null; then
            post_install_nixos "$package_link"
        fi
        return
    fi

    [ "$EUID" -ne 0 ] || die "Run getapp as your regular user on NixOS."
    command -v nix &>/dev/null || die "Nix is required on NixOS."

    local tmp_dir archive
    tmp_dir=$(mktemp -d)
    trap 'rm -rf -- "$tmp_dir"' EXIT
    archive="${tmp_dir}/${url##*/}"
    download "$url" "$archive"
    if declare -f verify_pinned_download &>/dev/null; then
        verify_pinned_download "$archive" "$url"
    fi

    lock_user_package
    mkdir -p "$INSTALL_BASE" "$BIN_DIR"
    build_nixos_package "$archive" "$package_link"

    ln -sfnT "${package_link}/bin/${NIXOS_EXEC_FILE}" "${BIN_DIR}/${PKG}"
    if [ -n "${NIXOS_DESKTOP_FILE:-}" ]; then
        mkdir -p "$DESKTOP_DIR"
        ln -sfnT "${package_link}/share/applications/${NIXOS_DESKTOP_FILE}" "$desktop_file"
    elif [ "${NEEDS_DESKTOP:-false}" = true ]; then
        mkdir -p "$DESKTOP_DIR" "$icon_dir"
        cp "${LIB_DIR}/icons/${PKG}.png" "${icon_dir}/getapp-${PKG}.png"
        write_user_desktop_entry "${BIN_DIR}/${PKG}" > "${tmp_dir}/${PKG}.desktop"
        install -m 644 "${tmp_dir}/${PKG}.desktop" "$desktop_file"
    fi
    log "Installed ${APP} ${VERSION:-latest} for the current user."
    if declare -f post_install_nixos &>/dev/null; then
        post_install_nixos "$package_link"
    fi
)
