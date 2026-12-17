# shellcheck shell=bash
# NixOS installs use the same vendor URLs as native installs.

verify_sha256() {
    local file="$1" expected="$2"
    printf '%s  %s\n' "$expected" "$file" | sha256sum --check --status \
        || die "SHA-256 mismatch for $(basename "$file")."
}

write_user_desktop_entry() {
    local executable="$1" line arguments
    # Desktop entries unescape values before parsing the quoted Exec argument.
    executable=${executable//\\/\\\\\\\\}
    executable=${executable//\"/\\\\\"}
    executable=${executable//\$/\\\\\$}
    executable=${executable//\`/\\\\\`}
    executable=${executable//%/%%}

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

install_nixos() (
    local url="$1" package_link="${INSTALL_BASE}/${PKG}"
    local desktop_file="${DESKTOP_DIR}/${PKG}.desktop"
    local icon_dir="${DATA_HOME}/icons/hicolor/256x256/apps"

    if [ "$DRY_RUN" = true ]; then
        log "NixOS/${ARCH} · ${APP} ${VERSION:-latest}"
        dlog "Vendor download: ${url}"
        dlog "Build Nix package: ${package_link}"
        dlog "Launcher: ${BIN_DIR}/${PKG}"
        if [ "${NEEDS_DESKTOP:-false}" = true ]; then
            dlog "Desktop: ${desktop_file}"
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
)
