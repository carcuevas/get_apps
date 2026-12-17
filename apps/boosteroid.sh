# shellcheck shell=bash
# shellcheck disable=SC2034 # App configuration is read by getapp.
PKG=boosteroid
EXEC_FILE=Boosteroid
VERSIONED=false
NEEDS_DESKTOP=true
NIXOS_EXEC_FILE=boosteroid

url_linux_amd64() {
    [ -z "$VERSION" ] || die "Boosteroid publishes a rolling portable archive without version selection."
    echo "https://boosteroid.com/linux/installer/boosteroid_portable.tar"
}

extract_boosteroid() {
    local archive="$1" executable="$2" member entry header
    # Read past zero records so a second archive cannot hide additional members.
    local tar_options=(--ignore-zeros --absolute-names --quoting-style=escape --file "$archive")
    member=$(TAR_OPTIONS='' tar "${tar_options[@]}" --list) || die "Invalid Boosteroid archive."
    case "$member" in
        Boosteroid|./Boosteroid) ;;
        *) die "Expected exactly one Boosteroid member in the archive." ;;
    esac
    entry=$(LC_ALL=C TAR_OPTIONS='' tar "${tar_options[@]}" --list --verbose) \
        || die "Invalid Boosteroid archive."
    [[ "$entry" == -* ]] || die "Boosteroid archive member must be a regular file."

    # Extract only bytes. Never apply archive paths, ownership, or mode bits.
    TAR_OPTIONS='' tar "${tar_options[@]}" --extract --to-stdout -- "$member" > "$executable" \
        || die "Could not extract Boosteroid."
    header=$(od -An -v -tx1 -w64 -N64 -- "$executable")
    # ELF64, little-endian, executable or PIE, EM_X86_64.
    [[ "$header" =~ ^\ 7f\ 45\ 4c\ 46\ 02\ 01\ 01(\ [0-9a-f]{2}){9}\ (02|03)\ 00\ 3e\ 00(\ [0-9a-f]{2}){44}$ ]] \
        || die "Boosteroid is not an x86-64 ELF executable."
    chmod 755 "$executable"
}

install_portable() (
    local url="$1" current="${INSTALL_BASE}/${PKG}"
    local releases="${current}-releases"
    local launcher="${BIN_DIR}/${PKG}" desktop="${DESKTOP_DIR}/${PKG}.desktop"
    if [ "$DRY_RUN" = true ]; then
        dlog "Download with wget: ${url}"
        dlog "Validate and compare SHA-256: ${current}"
        [ "$BACKEND" != nixos ] || dlog "Build the Boosteroid NixOS FHS wrapper"
        dlog "Launcher: ${launcher}"
        dlog "Desktop: ${desktop}"
        return
    fi

    [ "$EUID" -ne 0 ] || die "Install Boosteroid as your regular user."
    command -v wget &>/dev/null || die "wget is required to download Boosteroid."
    if [ "$BACKEND" = nixos ]; then
        command -v nix &>/dev/null || die "Nix is required on NixOS."
    fi

    umask 077
    mkdir -p "$releases" "$BIN_DIR" "$DESKTOP_DIR"
    exec 9>"${releases}/.lock"
    flock -x 9

    local release archive archive_hash executable_hash previous="" installed_backend=native
    local desktop_tmp=""
    release=$(mktemp -d "${releases}/release.XXXXXXXX")
    trap '
        if [ -n "$desktop_tmp" ]; then rm -f -- "$desktop_tmp"; fi
        if [ "$(readlink -- "$current")" != "$release" ]; then rm -rf -- "$release"; fi
    ' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    archive="${release}/${url##*/}"

    if [ -d "$desktop" ] && [ ! -L "$desktop" ]; then
        die "Boosteroid desktop entry path is a directory: $desktop"
    fi
    desktop_tmp=$(mktemp "${DESKTOP_DIR}/.${PKG}.desktop.XXXXXXXX")
    write_user_desktop_entry "$launcher" > "$desktop_tmp"
    chmod 644 "$desktop_tmp"

    log "Downloading the official Boosteroid portable archive..."
    wget --no-verbose -O "$archive" -- "$url" || die "Download failed: $url"
    archive_hash=$(sha256sum < "$archive")
    archive_hash=${archive_hash%% *}
    if [ -L "${current}/runtime" ]; then
        installed_backend=nixos
    fi
    # Older NixOS installs linked app/ into the read-only Nix store.
    if [ "$SUBCOMMAND" = update ] && [ "$BACKEND" = "$installed_backend" ] &&
        [ ! -L "${current}/app" ] &&
        [ -r "${current}/archive.sha256" ] &&
        [ "$archive_hash" = "$(cat "${current}/archive.sha256")" ] &&
        [ -x "$launcher" ] &&
        (cd "${current}" && sha256sum --check --status executable.sha256); then
        mv -fT -- "$desktop_tmp" "$desktop"
        log "Boosteroid is up to date (SHA-256 ${archive_hash})."
        return
    fi

    mkdir "${release}/app"
    extract_boosteroid "$archive" "${release}/app/${EXEC_FILE}"
    executable_hash=$(sha256sum < "${release}/app/${EXEC_FILE}")
    printf '%s\n' "$archive_hash" > "${release}/archive.sha256"
    printf '%s  app/%s\n' "${executable_hash%% *}" "$EXEC_FILE" > "${release}/executable.sha256"
    rm -- "$archive"

    if [ "$BACKEND" = nixos ]; then
        build_nixos_package "${release}/app" "${release}/runtime"
        [ -x "${release}/runtime/bin/${NIXOS_EXEC_FILE}" ] \
            || die "Boosteroid FHS build did not produce the launcher."
    fi
    mkdir "${release}/bin"
    install -m 755 "${LIB_DIR}/boosteroid-launcher" "${release}/bin/${PKG}"

    if [ -L "$current" ]; then
        previous=$(readlink -f -- "$current")
        ln -s -- "$previous" "${release}/previous"
    fi

    ln -sfnT -- "${current}/bin/${PKG}" "$launcher"
    ln -s -- "$release" "${release}/activate"
    mv -fT -- "${release}/activate" "$current"
    # Notify application-menu watchers once the launcher resolves.
    mv -fT -- "$desktop_tmp" "$desktop"
    log "Installed Boosteroid for the current user (SHA-256 ${archive_hash})."
)
