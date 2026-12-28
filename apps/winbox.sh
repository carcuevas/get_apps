PKG=winbox
EXEC_FILE=WinBox
ARCHIVE_FORMAT=zip
NEEDS_DESKTOP=true
NEEDS_CHROME_SANDBOX=false
NIXOS_EXEC_FILE=WinBox
NIXOS_ARM64=true

verify_pinned_download() {
    if [ "$VERSION" = 4.5 ]; then
        verify_sha256 "$1" 5192817089eb91ac5d03edc68661b2603ef81f8098627ab4fd9425b6cc7546a2
    fi
}

# No API for the latest WinBox version. Run getapp install winbox -v VERSION.
# macOS build is a universal binary (Intel + Apple Silicon) distributed as a single DMG
# Linux ARM64: MikroTik only ships x86_64, so we install that build and run it through box64

url_linux_amd64() { echo "https://download.mikrotik.com/routeros/winbox/${VERSION}/WinBox_Linux.zip"; }
url_linux_arm64() { echo "https://download.mikrotik.com/routeros/winbox/${VERSION}/WinBox_Linux.zip"; }
url_macos_amd64() { echo "https://download.mikrotik.com/routeros/winbox/${VERSION}/WinBox.dmg"; }
url_macos_arm64() { echo "https://download.mikrotik.com/routeros/winbox/${VERSION}/WinBox.dmg"; }

# The zip extracts flat (WinBox binary + an assets/ dir) — the generic "single
# subdir" fallback in common.sh would only pick up assets/, so flatten it all.
# On Linux ARM64 the x86_64 binary is renamed and EXEC_FILE becomes a box64 launcher.
post_extract() {
    local extract_dir="$1" dest_dir="$2"
    rm -rf "$dest_dir"
    mkdir -p "$dest_dir"
    mv "${extract_dir}"/* "$dest_dir"/
    chmod 755 "${dest_dir}/${EXEC_FILE}"

    [ "$OS" = "linux" ] && [ "$ARCH" = "arm64" ] || return 0

    # box64 forwards these Qt/X11 libs to their native arm64 builds, so they must be installed
    ensure_packages box64 \
        pacman:"xcb-util-wm xcb-util-image xcb-util-keysyms xcb-util-renderutil libxkbcommon-x11 fontconfig freetype2 libglvnd" \
        apt:"libxcb-icccm4 libxcb-image0 libxcb-keysyms1 libxcb-render-util0 libxkbcommon-x11-0 libfontconfig1 libfreetype6 libgl1 libegl1" \
        dnf:"xcb-util-wm xcb-util-image xcb-util-keysyms xcb-util-renderutil libxkbcommon-x11 fontconfig freetype libglvnd-glx libglvnd-egl"

    mv "${dest_dir}/${EXEC_FILE}" "${dest_dir}/${EXEC_FILE}.x86_64"
    cat > "${dest_dir}/${EXEC_FILE}" <<EOF
#!/bin/sh
# WinBox is x86_64-only — run it through box64 on ARM64
exec box64 "\$(dirname "\$(readlink -f "\$0")")/${EXEC_FILE}.x86_64" "\$@"
EOF
    chmod 755 "${dest_dir}/${EXEC_FILE}"
}
