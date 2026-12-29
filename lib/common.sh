# shellcheck shell=bash
# common.sh — shared functions for getapp
# Sourced by getapp; not executed directly.

# ── Helpers ───────────────────────────────────────────────────────────────────

die()  { echo "Error: $*" >&2; exit 1; }
log()  { echo "  $*"; }
dlog() { echo "  [dry-run] $*"; }

# ── Platform detection ────────────────────────────────────────────────────────

detect_platform() {
    case "$(uname -s)" in
        Linux)  OS=linux  ;;
        Darwin) OS=macos  ;;
        *)      die "Unsupported OS: $(uname -s)" ;;
    esac

    case "$(uname -m)" in
        x86_64)        ARCH=amd64 ;;
        aarch64|arm64) ARCH=arm64 ;;
        *)             die "Unsupported architecture: $(uname -m)" ;;
    esac

    BACKEND=native
    if [ "$OS" = linux ] && [ -r /etc/os-release ] && grep -Eq '^ID=("nixos"|nixos)$' /etc/os-release; then
        BACKEND=nixos
    fi
}

set_user_install_paths() {
    DATA_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}"
    INSTALL_BASE="${DATA_HOME}/getapp/packages"
    BIN_DIR="${HOME}/.local/bin"
    DESKTOP_DIR="${DATA_HOME}/applications"
}

set_install_paths() {
    if [ "$BACKEND" = nixos ]; then
        set_user_install_paths
    elif [ "$OS" = "linux" ]; then
        INSTALL_BASE="/opt"
        BIN_DIR="/usr/local/bin"
        DESKTOP_DIR="/usr/share/applications"
    else
        INSTALL_BASE="/usr/local/opt"
        BIN_DIR="/usr/local/bin"
        DESKTOP_DIR=""
    fi
}

# ── Download ──────────────────────────────────────────────────────────────────

download() {
    local url="$1" dest="$2"
    if [ "$DRY_RUN" = "true" ]; then
        dlog "Download: ${url}"
        dlog "      to: ${dest}"
        return
    fi
    if command -v wget &>/dev/null; then
        wget -q --show-progress -O "$dest" "$url" || die "Download failed: $url"
    elif command -v curl &>/dev/null; then
        curl -fL --progress-bar -o "$dest" "$url"  || die "Download failed: $url"
    else
        die "Neither wget nor curl found. Install one of them first."
    fi
}

# ── Extraction ────────────────────────────────────────────────────────────────

extract_archive() {
    local file="$1" dest="$2"
    [ "$DRY_RUN" = "true" ] && { dlog "Extract: $file → $dest"; return; }
    mkdir -p "$dest"
    case "$file" in
        *.tar.gz|*.tgz) tar -xzf "$file" -C "$dest" || die "Failed to extract $file" ;;
        *.zip)           unzip -q  "$file" -d "$dest" || die "Failed to extract $file" ;;
        *.deb)
            command -v ar &>/dev/null || die "ar (binutils) is required to extract .deb packages"
            local deb_tmp
            deb_tmp=$(mktemp -d)
            (cd "$deb_tmp" && ar x "$file") || { rm -rf "$deb_tmp"; die "Failed to extract $file"; }
            local data_tar
            data_tar=$(find "$deb_tmp" -maxdepth 1 -name 'data.tar.*' | head -1)
            [ -z "$data_tar" ] && { rm -rf "$deb_tmp"; die "No data.tar.* found inside $file"; }
            tar -xf "$data_tar" -C "$dest" || { rm -rf "$deb_tmp"; die "Failed to extract $data_tar"; }
            rm -rf "$deb_tmp"
            ;;
        *)               die "Unknown archive format: $file" ;;
    esac
}

# ── Filesystem ────────────────────────────────────────────────────────────────

lock_user_package() {
    mkdir -p "${INSTALL_BASE}/.locks"
    exec 9>"${INSTALL_BASE}/.locks/${PKG}"
    flock -x 9
}

make_symlink() {
    local src="$1" dest="$2"
    [ "$DRY_RUN" = "true" ] && { dlog "Symlink: $dest → $src"; return; }
    ln -sf "$src" "$dest"
}

install_desktop_entry() {
    [ "$OS" != "linux" ]                    && return
    [ "${NEEDS_DESKTOP:-false}" = "false" ] && return
    [ -z "${DESKTOP_DIR:-}" ]               && return

    if [ "$DRY_RUN" = "true" ]; then
        dlog "Desktop: ${DESKTOP_DIR}/${PKG}.desktop"
        return
    fi

    if [ -f "${LIB_DIR}/${PKG}.desktop" ]; then
        cp "${LIB_DIR}/${PKG}.desktop" "${DESKTOP_DIR}/"
    else
        sed "s/_APP_/${PKG}/g" < "${LIB_DIR}/_APP_.desktop" > "${DESKTOP_DIR}/${PKG}.desktop"
    fi
    [ -f "${LIB_DIR}/icons/${PKG}.png" ] && cp "${LIB_DIR}/icons/${PKG}.png" "${DEST_DIR}/icon.png"
}

set_chrome_sandbox() {
    [ "${NEEDS_CHROME_SANDBOX:-false}" = "false" ] && return
    if [ "$DRY_RUN" = "true" ]; then
        dlog "Sandbox: chown root + chmod 4755 ${DEST_DIR}/chrome-sandbox"
        return
    fi
    # Some archive layouts (e.g. a raw AppImage) don't ship a separate
    # chrome-sandbox binary — sandboxing is bundled inside instead.
    [ -f "${DEST_DIR}/chrome-sandbox" ] || return 0
    chown root: "${DEST_DIR}/chrome-sandbox"
    chmod 4755  "${DEST_DIR}/chrome-sandbox"
}

# ── System packages ───────────────────────────────────────────────────────────

# ensure_packages <required-cmd> pacman:"pkgs" apt:"pkgs" dnf:"pkgs"
# Installs distro packages with the system package manager (official repos only).
# Always includes the package named after <required-cmd>; dies if it's still missing.
ensure_packages() {
    local cmd="$1"; shift
    local spec mgr="" pkgs=""
    for spec in "$@"; do
        local m="${spec%%:*}"
        [ "$m" = "apt" ] && m=apt-get
        command -v "$m" &>/dev/null || continue
        mgr="${spec%%:*}"
        pkgs="${spec#*:}"
        break
    done

    log "Installing system packages: ${cmd} ${pkgs}"
    # shellcheck disable=SC2086
    case "$mgr" in
        pacman) pacman -S --needed --noconfirm "$cmd" $pkgs ;;
        apt)    apt-get update -qq && apt-get install -y "$cmd" $pkgs ;;
        dnf)    dnf install -y "$cmd" $pkgs ;;
        *)      log "No supported package manager found (pacman/apt/dnf)." ;;
    esac || log "Package install failed — continuing."

    command -v "$cmd" &>/dev/null || die "${cmd} is required but not installed. Install it manually and re-run."
}

# ── Version helpers ───────────────────────────────────────────────────────────

gh_latest() {
    local owner="$1" repo="$2"
    curl -s "https://api.github.com/repos/${owner}/${repo}/releases/latest" \
        | grep '"tag_name"' | head -1 | cut -d'"' -f4 | sed 's/^v//'
}

hashicorp_latest() {
    local pkg="$1"
    curl -s "https://checkpoint-api.hashicorp.com/v1/check/${pkg}" \
        | grep -o '"current_version":"[^"]*"' | cut -d'"' -f4
}

# ── App config reset (prevents leaking between configs in update_all) ─────────

reset_app_config() {
    unset PKG EXEC_FILE ARCHIVE_FORMAT VERSIONED NEEDS_DESKTOP NEEDS_CHROME_SANDBOX
    unset NIXOS_EXEC_FILE NIXOS_DESKTOP_FILE NIXOS_DESKTOP_ID NIXOS_ARM64 APP_BACKEND
    unset -f get_latest 2>/dev/null || true
    unset -f url_linux_amd64 url_linux_arm64 url_macos_amd64 url_macos_arm64 2>/dev/null || true
    unset -f post_extract post_install post_install_nixos 2>/dev/null || true
    unset -f verify_pinned_download 2>/dev/null || true
    unset -f install_portable install_linux_arm64 uninstall_linux_arm64 2>/dev/null || true
}

# ── Main install orchestrator ─────────────────────────────────────────────────

# Apps without an ARM64 Linux build can replace the whole install on that
# platform, whatever the distro, by defining install_linux_arm64.
has_linux_arm64_installer() {
    declare -f install_linux_arm64 &>/dev/null && [ "$OS" = linux ] && [ "$ARCH" = arm64 ]
}

check_app_platform() {
    if [ "$BACKEND" = nixos ]; then
        if [ -z "${NIXOS_EXEC_FILE:-}" ] || { [ "$ARCH" = arm64 ] && [ "${NIXOS_ARM64:-false}" != true ]; }; then
            printf '%s\n' "${APP} has no GetApps package for NixOS/${ARCH} yet."
            return 1
        fi
    fi
    if [ "${APP_BACKEND:-$BACKEND}" != "$BACKEND" ] ||
        ! declare -f "url_${OS}_${ARCH}" &>/dev/null; then
        printf '%s\n' "${APP} is not available for ${OS}/${ARCH} using the ${BACKEND} backend."
        return 1
    fi
    return 0
}

install_app() {
    local platform_error
    platform_error=$(check_app_platform) || die "$platform_error"

    # Resolve version
    if [ -z "$VERSION" ] && declare -f get_latest &>/dev/null; then
        log "Fetching latest version..."
        if ! VERSION=$(get_latest) || [ -z "$VERSION" ]; then
            die "Could not determine latest version for ${APP}."
        fi
        log "Latest: ${VERSION}"
    fi

    # If still no version and this app requires one, abort
    if [ -z "$VERSION" ] && [ "${VERSIONED:-true}" = "true" ]; then
        die "${APP} requires a version. Run getapp ${SUBCOMMAND} ${APP} -v VERSION."
    fi
    [[ -z "$VERSION" || "$VERSION" =~ ^[[:alnum:]][[:alnum:].+_-]*$ ]] \
        || die "Invalid version: ${VERSION}"

    # Build platform URL
    local url_func="url_${OS}_${ARCH}"
    local SRC_URL
    SRC_URL=$($url_func) || return

    if declare -f install_portable &>/dev/null; then
        set_user_install_paths
        install_portable "$SRC_URL"
        return
    fi

    if has_linux_arm64_installer; then
        set_user_install_paths
        install_linux_arm64 "$SRC_URL"
        return
    fi

    if [ "$BACKEND" = nixos ]; then
        install_nixos "$SRC_URL"
        return
    fi

    # Destination directory
    if [ "${VERSIONED:-true}" = "true" ] && [ -n "$VERSION" ]; then
        DEST_DIR="${INSTALL_BASE}/${PKG}_${VERSION}"
    else
        DEST_DIR="${INSTALL_BASE}/${PKG}"
    fi

    # Prefer the extension on the actual URL over the app's static default —
    # some apps ship a different archive type per architecture (e.g. an
    # AppImage on amd64 but a .deb on arm64).
    local fmt="${ARCHIVE_FORMAT:-tar.gz}"
    case "$SRC_URL" in
        *.dmg)                  fmt="dmg" ;;
        *.deb)                  fmt="deb" ;;
        *.[Aa]pp[Ii]mage)       fmt="appimage" ;;
        *.tar.gz|*.tgz)         fmt="tar.gz" ;;
        *.zip)                  fmt="zip" ;;
    esac
    local TMP_ARCHIVE="/tmp/${PKG}_${VERSION:-latest}.${fmt}"
    local TMP_EXTRACT="/tmp/${PKG}_extract_$$"

    # Dry-run: print plan and return
    if [ "$DRY_RUN" = "true" ]; then
        echo ""
        printf "  %-14s %s\n" "App:"      "${APP}"
        printf "  %-14s %s\n" "Platform:" "${OS}/${ARCH}"
        printf "  %-14s %s\n" "Version:"  "${VERSION:-latest}"
        printf "  %-14s %s\n" "URL:"      "${SRC_URL}"
        printf "  %-14s %s\n" "Install:"  "${DEST_DIR}"
        printf "  %-14s %s\n" "Binary:"   "${BIN_DIR}/${PKG}"
        [ "${NEEDS_DESKTOP:-false}"        = "true" ] && printf "  %-14s %s\n" "Desktop:"  "${DESKTOP_DIR:-N/A}/${PKG}.desktop"
        if [ "${NEEDS_CHROME_SANDBOX:-false}" = "true" ] && [ "$fmt" != appimage ]; then
            printf "  %-14s %s\n" "Sandbox:" "chrome-sandbox (setuid root)"
        fi
        echo ""
        return
    fi

    log "Installing ${APP} ${VERSION:-latest} (${OS}/${ARCH})..."

    # AppImage — download to tmp first, then mv (avoids "Text file busy" on running apps)
    if [ "$fmt" = "appimage" ]; then
        mkdir -p "$DEST_DIR"
        download "$SRC_URL" "$TMP_ARCHIVE"
        chmod +x "$TMP_ARCHIVE"
        mv "$TMP_ARCHIVE" "${DEST_DIR}/${EXEC_FILE}"
    elif [ "$fmt" = "dmg" ]; then
        local TMP_MOUNT="/tmp/${PKG}_mnt_$$"
        mkdir -p "$TMP_MOUNT"
        download "$SRC_URL" "$TMP_ARCHIVE"
        hdiutil attach -nobrowse -quiet "$TMP_ARCHIVE" -mountpoint "$TMP_MOUNT" \
            || die "Failed to mount DMG"
        local app_src
        app_src=$(find "$TMP_MOUNT" -maxdepth 1 -name "*.app" | head -1)
        [ -z "$app_src" ] && { hdiutil detach "$TMP_MOUNT" 2>/dev/null; die "No .app bundle in DMG"; }
        rm -rf "$DEST_DIR"
        mkdir -p "$DEST_DIR"
        cp -r "$app_src" "$DEST_DIR/"
        hdiutil detach "$TMP_MOUNT" -quiet 2>/dev/null || true
        rm -rf "$TMP_MOUNT" "$TMP_ARCHIVE"
        local app_name
        app_name=$(basename "$app_src")
        local inner_bin
        inner_bin=$(find "$DEST_DIR/${app_name}/Contents/MacOS" -maxdepth 1 -type f | head -1)
        [ -n "$inner_bin" ] && EXEC_FILE="${app_name}/Contents/MacOS/$(basename "$inner_bin")"
        declare -f post_extract &>/dev/null && post_extract "$DEST_DIR" "$DEST_DIR"
    else
        mkdir -p "$TMP_EXTRACT"
        download "$SRC_URL" "$TMP_ARCHIVE"
        extract_archive "$TMP_ARCHIVE" "$TMP_EXTRACT"
        rm -f "$TMP_ARCHIVE"

        if declare -f post_extract &>/dev/null; then
            mkdir -p "$DEST_DIR"
            post_extract "$TMP_EXTRACT" "$DEST_DIR"
        else
            # Single extracted subdirectory → rename it to DEST_DIR
            local ndirs
            ndirs=$(find "$TMP_EXTRACT" -maxdepth 1 -mindepth 1 -type d | wc -l | tr -d ' ')
            if [ "$ndirs" -eq 1 ]; then
                local subdir
                subdir=$(find "$TMP_EXTRACT" -maxdepth 1 -mindepth 1 -type d)
                rm -rf "$DEST_DIR"
                mv "$subdir" "$DEST_DIR"
            else
                # Multiple files (e.g. single binary in zip) — move all into DEST_DIR
                rm -rf "$DEST_DIR"
                mkdir -p "$DEST_DIR"
                mv "$TMP_EXTRACT"/* "$DEST_DIR/"
            fi
        fi
        rm -rf "$TMP_EXTRACT"
    fi

    # Keep older releases identifiable after an update moves the active link.
    install -m 644 /dev/null "${DEST_DIR}/.getapp-installed"

    # Versioned symlink: /opt/terraform → /opt/terraform_1.8.0
    if [ "${VERSIONED:-true}" = "true" ] && [ -n "$VERSION" ]; then
        rm -f "${INSTALL_BASE}/${PKG}"
        make_symlink "$DEST_DIR" "${INSTALL_BASE}/${PKG}"
    fi

    make_symlink "${INSTALL_BASE}/${PKG}/${EXEC_FILE}" "${BIN_DIR}/${PKG}"

    install_desktop_entry
    set_chrome_sandbox

    # Per-app post-install hook (e.g. extra desktop files)
    declare -f post_install &>/dev/null && post_install

    echo "Done. ${APP} ${VERSION:-latest} installed successfully."
}

# ── List / update ─────────────────────────────────────────────────────────────

list_apps() {
    detect_platform
    echo "Available apps:"
    local config APP
    for config in "${APPS_DIR}"/*.sh; do
        APP=$(basename "$config" .sh)
        reset_app_config
        # shellcheck source=/dev/null
        source "$config"
        check_app_platform >/dev/null || continue
        echo "  - ${APP}"
    done
}

update_all() {
    detect_platform

    for f in "${APPS_DIR}"/*.sh; do
        APP=$(basename "$f" .sh)
        VERSION=""
        reset_app_config
        # shellcheck source=/dev/null
        source "$f"
        # A package for a different platform cannot be updated here.
        check_app_platform >/dev/null || continue
        set_install_paths
        if declare -f install_portable &>/dev/null; then
            set_user_install_paths
            [ -L "${INSTALL_BASE}/${PKG}" ] || continue
            if [ "$EUID" -eq 0 ] && [ "$DRY_RUN" = false ]; then
                log "Update ${APP} separately as your regular user."
                continue
            fi
        fi
        if has_linux_arm64_installer; then
            set_user_install_paths
        fi
        if [ "$BACKEND" = nixos ] || has_linux_arm64_installer; then
            [ -L "${INSTALL_BASE}/${PKG}" ] || continue
            if [ "${VERSIONED:-true}" = true ] && ! declare -f get_latest &>/dev/null; then
                log "Update ${APP} with getapp update ${APP} -v VERSION."
                continue
            fi
        fi
        log "Updating ${APP}..."
        install_app
    done
}
