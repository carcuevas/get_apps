PKG=winbox
EXEC_FILE=WinBox
ARCHIVE_FORMAT=zip
NEEDS_DESKTOP=true
NEEDS_CHROME_SANDBOX=false
NIXOS_EXEC_FILE=WinBox
NIXOS_ARM64=true
MACOS_APP=WinBox.app

verify_pinned_download() {
    [ "$VERSION" = 4.5 ] || return 0
    case "${1##*/}" in
        *.dmg) verify_sha256 "$1" 5b74abd05e28698355dd63a52b2d11b9deef06b7f29a4c79c6b91ecc8f8904bf ;;
        *)     verify_sha256 "$1" 5192817089eb91ac5d03edc68661b2603ef81f8098627ab4fd9425b6cc7546a2 ;;
    esac
}

# No API for the latest WinBox version. Run getapp install winbox -v VERSION.
# macOS build is a universal binary (Intel + Apple Silicon) distributed as a single DMG
# Linux ARM64: MikroTik only ships x86_64, so we install that build in ~/bin and run it through FEX

url_linux_amd64() { echo "https://download.mikrotik.com/routeros/winbox/${VERSION}/WinBox_Linux.zip"; }
url_linux_arm64() { echo "https://download.mikrotik.com/routeros/winbox/${VERSION}/WinBox_Linux.zip"; }
url_macos_amd64() { echo "https://download.mikrotik.com/routeros/winbox/${VERSION}/WinBox.dmg"; }
url_macos_arm64() { echo "https://download.mikrotik.com/routeros/winbox/${VERSION}/WinBox.dmg"; }

# The zip extracts flat (WinBox binary + an assets/ dir) — the generic "single
# subdir" fallback in common.sh would only pick up assets/, so flatten it all.
post_extract() {
    local extract_dir="$1" dest_dir="$2"
    rm -rf "$dest_dir"
    mkdir -p "$dest_dir"
    mv "${extract_dir}"/* "$dest_dir"/
    chmod 755 "${dest_dir}/${EXEC_FILE}"
}

# ── Linux ARM64 (every distro): ~/bin/winbox_VERSION run through FEX ──────────

WINBOX_LAUNCHER_MARK="# GetApps WinBox launcher (FEX)"

find_fex() {
    # Prefer the stable NixOS path so menu entries survive system updates.
    if [ -x /run/current-system/sw/bin/FEX ]; then
        echo /run/current-system/sw/bin/FEX
    else
        # Older FEX releases name the same program FEXInterpreter.
        type -P FEX || type -P FEXInterpreter
    fi
}

write_winbox_desktop_entry() {
    local fex="$1" link="$2"
    cat <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=WinBox
GenericName=MikroTik Router Management
Comment=Configure and manage MikroTik RouterOS devices
Exec="$(desktop_exec_escape "$fex")" "$(desktop_exec_escape "${link}/${EXEC_FILE}")"
Icon=${link}/assets/img/winbox.png
Path=${link}
Terminal=false
StartupNotify=true
Categories=Network;System;
Keywords=MikroTik;RouterOS;WinBox;Network;Router;
EOF
}

install_linux_arm64() (
    local url="$1" link="${HOME}/bin/${PKG}"
    local release="${link}_${VERSION}" launcher="${BIN_DIR}/${PKG}"
    local desktop="${DESKTOP_DIR}/${PKG}.desktop"

    if [ "$DRY_RUN" = true ]; then
        log "Linux/${ARCH} · ${APP} ${VERSION} through FEX"
        dlog "Vendor download: ${url}"
        dlog "Install: ${release}"
        dlog "Symlink: ${link} → ${release}"
        dlog "Launcher: ${launcher}"
        dlog "Desktop: ${desktop}"
        return
    fi

    [ "$EUID" -ne 0 ] || die "Install WinBox as your regular user on ARM64 (without sudo)."
    command -v unzip &>/dev/null || die "unzip is required to install WinBox."
    local fex
    fex=$(find_fex) \
        || die "WinBox needs FEX on ARM64. Install FEX (https://fex-emu.com) and re-run."
    if [ -e "$link" ] && [ ! -L "$link" ]; then
        die "${link} exists and is not a symlink. Move it away and re-run."
    fi

    local tmp_dir
    tmp_dir=$(mktemp -d)
    trap 'rm -rf -- "$tmp_dir"' EXIT
    download "$url" "${tmp_dir}/WinBox_Linux.zip"
    verify_pinned_download "${tmp_dir}/WinBox_Linux.zip"
    extract_archive "${tmp_dir}/WinBox_Linux.zip" "${tmp_dir}/contents"
    [ -f "${tmp_dir}/contents/${EXEC_FILE}" ] || die "No ${EXEC_FILE} binary in the WinBox archive."
    chmod 755 "${tmp_dir}/contents/${EXEC_FILE}"

    lock_user_package
    mkdir -p "$release" "$BIN_DIR" "$DESKTOP_DIR"
    # Replace files instead of writing into them: WinBox may be running.
    cp -R --remove-destination "${tmp_dir}/contents/." "$release/"
    touch "${release}/.getapp-installed"
    ln -sfnT "$release" "$link"
    # Records the install, and releases the Nix package of older box64 installs.
    ln -sfnT "$release" "${INSTALL_BASE}/${PKG}"
    rm -f "${DATA_HOME}/icons/hicolor/256x256/apps/getapp-${PKG}.png"

    {
        printf '#!/usr/bin/env bash\n%s\n' "$WINBOX_LAUNCHER_MARK"
        printf 'cd %q && exec %q %q "$@"\n' "$link" "$fex" "${link}/${EXEC_FILE}"
    } > "${tmp_dir}/launcher"
    write_winbox_desktop_entry "$fex" "$link" > "${tmp_dir}/desktop"
    # install(1) unlinks first, so an old launcher symlink is not followed.
    install -m 755 "${tmp_dir}/launcher" "$launcher"
    install -m 644 "${tmp_dir}/desktop" "$desktop"

    log "Installed ${APP} ${VERSION} in ${release} for the current user."
    if [ -L "/opt/${PKG}" ]; then
        log "An older install remains in /opt. Remove it with: sudo getapp uninstall ${PKG}"
    fi
)

uninstall_linux_arm64() {
    local link="${HOME}/bin/${PKG}" record="${INSTALL_BASE}/${PKG}"
    local launcher="${BIN_DIR}/${PKG}" desktop="${DESKTOP_DIR}/${PKG}.desktop"
    local target release

    target=$(readlink "$record") || target=""
    if [[ "$target" != "${link}_"* ]]; then
        # Older NixOS installs ran a Nix package through box64.
        if [ "$BACKEND" = nixos ]; then
            uninstall_user_package "$record" "$launcher"
        fi
        return 0
    fi

    if [ -f "$launcher" ] && grep -Fxq "$WINBOX_LAUNCHER_MARK" "$launcher"; then
        remove_install_path "$launcher"
    fi
    if [ -f "$desktop" ] && grep -Fxq "Path=${link}" "$desktop"; then
        remove_install_path "$desktop"
    fi
    if [ "$(readlink "$link")" = "$target" ]; then
        remove_install_path "$link"
    fi
    # Keep WinBox directories that GetApps did not install.
    for release in "${link}_"*; do
        if [ -f "${release}/.getapp-installed" ] && [ ! -L "$release" ]; then
            remove_install_path "$release"
        fi
    done
    remove_install_path "$record"
}
