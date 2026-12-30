# shellcheck shell=bash
# macOS installs are per user and never need sudo. This file has to work with
# the bash 3.2 and the BSD tools that ship with macOS.

MACOS_LAUNCHER_MARK="# GetApps macOS launcher"

set_macos_install_paths() {
    if [ "$EUID" -eq 0 ]; then
        # Root can only mean removing an older system-wide install.
        INSTALL_BASE="/usr/local/opt"
        BIN_DIR="/usr/local/bin"
        # shellcheck disable=SC2034 # Read by common.sh and uninstall.sh.
        DESKTOP_DIR=""
    else
        set_user_install_paths
    fi
}

# verify_github_digest <archive> <owner/repo> <tag>
# Checks a release asset against the SHA-256 GitHub records for it. Older macOS
# releases have no jq, so this reads GitHub's one-field-per-line JSON with awk.
verify_github_digest() {
    local archive="$1" repo="$2" tag="$3" digest
    digest=$(curl -fsSL "https://api.github.com/repos/${repo}/releases/tags/${tag}" \
        | awk -F '"' -v asset="${archive##*/}" '
            $2 == "name" { current = $4 }
            $2 == "digest" && current == asset { print $4 }') \
        || die "Could not read the upstream checksum for ${archive##*/}."
    [[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]] || die "No valid upstream checksum for ${archive##*/}."
    verify_sha256 "$archive" "${digest#sha256:}"
}

# Prints a "launcher-name path-inside-bundle" line for each of MACOS_LINKS.
macos_links() {
    local relative
    for relative in ${MACOS_LINKS:-}; do
        printf '%s %s\n' "${relative##*/}" "$relative"
    done
}

# Installs MACOS_APP from a DMG into ~/Applications.
install_macos_app() (
    local url="$1" app="${HOME}/Applications/${MACOS_APP}" record="${INSTALL_BASE}/${PKG}"
    local archive="${url##*/}" name relative tmp_dir source

    if [ "$DRY_RUN" = true ]; then
        log "macOS/${ARCH} · ${APP} ${VERSION:-latest} for the current user"
        dlog "Download: ${url}"
        dlog "Install: ${app}"
        if [ -n "${MACOS_LINKS:-}" ]; then
            macos_links | while read -r name relative; do
                dlog "Symlink: ${BIN_DIR}/${name} → ${app}/${relative}"
            done
        else
            dlog "Launcher: ${BIN_DIR}/${PKG}"
        fi
        return
    fi

    if { [ -e "$app" ] || [ -L "$app" ]; } && [ ! -f "${record}/.getapp-installed" ]; then
        die "${app} exists and was not installed by GetApps. Move it away and re-run."
    fi

    mkdir -p "$INSTALL_BASE" "$BIN_DIR" "${HOME}/Applications"
    # Same volume as the destination, so the final move is a rename.
    tmp_dir=$(mktemp -d "${HOME}/Applications/.getapp.XXXXXXXX")
    # The trap can run inside a failing function, whose locals (such as archive)
    # shadow the ones here.
    trap '
        if [ -d "${tmp_dir}/mount" ]; then
            hdiutil detach -quiet -force "${tmp_dir}/mount" || true
            rmdir "${tmp_dir}/mount" || true
        fi
        if [ -d "${tmp_dir}/old.app" ] && [ ! -e "$app" ]; then mv "${tmp_dir}/old.app" "$app"; fi
        rm -rf -- "${tmp_dir:?}/new.app" "${tmp_dir:?}/old.app" "${tmp_dir:?}/download"
        rmdir "$tmp_dir" || true
    ' EXIT
    mkdir "${tmp_dir}/download"
    trap 'exit 130' INT
    trap 'exit 143' TERM

    log "Installing ${APP} ${VERSION:-latest} (${OS}/${ARCH})..."
    download "$url" "${tmp_dir}/download/${archive}"
    if declare -f verify_pinned_download &>/dev/null; then
        verify_pinned_download "${tmp_dir}/download/${archive}" "$url"
    fi

    mkdir "${tmp_dir}/mount"
    hdiutil attach -quiet -nobrowse -readonly -mountpoint "${tmp_dir}/mount" "${tmp_dir}/download/${archive}" \
        || die "Failed to mount ${archive}."
    source="${tmp_dir}/mount/${MACOS_APP}"
    [ -d "$source" ] || die "No ${MACOS_APP} in ${archive}."
    # ditto keeps the symlinks and metadata that code signatures cover.
    ditto "$source" "${tmp_dir}/new.app" || die "Failed to copy ${MACOS_APP}."

    if [ -e "$app" ] || [ -L "$app" ]; then
        mv "$app" "${tmp_dir}/old.app"
    fi
    mv "${tmp_dir}/new.app" "$app"
    mkdir -p "$record"
    printf '%s\n' "${VERSION:-latest}" > "${record}/.getapp-installed"

    if [ -n "${MACOS_LINKS:-}" ]; then
        macos_links | while read -r name relative; do
            ln -sf "${app}/${relative}" "${BIN_DIR}/${name}"
        done
    else
        # Write a new file, so an old launcher symlink is not followed.
        # shellcheck disable=SC2016 # The launcher expands HOME itself.
        printf '#!/bin/sh\n%s\nexec open -a "$HOME/Applications/%s" --args "$@"\n' \
            "$MACOS_LAUNCHER_MARK" "$MACOS_APP" > "${BIN_DIR}/.${PKG}.new"
        chmod 755 "${BIN_DIR}/.${PKG}.new"
        mv -f "${BIN_DIR}/.${PKG}.new" "${BIN_DIR}/${PKG}"
    fi
    echo "Done. ${APP} ${VERSION:-latest} installed in ${app}."
)

uninstall_macos_app() {
    local app="${HOME}/Applications/${MACOS_APP}" record="${INSTALL_BASE}/${PKG}"
    local launcher="${BIN_DIR}/${PKG}" name relative target
    [ -f "${record}/.getapp-installed" ] || return 0

    while read -r name relative; do
        [ -n "$name" ] || continue
        target=$(readlink "${BIN_DIR}/${name}") || target=""
        if [ "$target" = "${app}/${relative}" ]; then
            remove_install_path "${BIN_DIR}/${name}"
        fi
    done <<< "$(macos_links)"
    if [ -f "$launcher" ] && [ ! -L "$launcher" ] && grep -Fxq "$MACOS_LAUNCHER_MARK" "$launcher"; then
        remove_install_path "$launcher"
    fi
    remove_install_path "$app"
    remove_install_path "$record"
}

macos_legacy_note() {
    if [ -e "/usr/local/opt/${PKG}" ] && [ -L "/usr/local/bin/${PKG}" ]; then
        case "$(readlink "/usr/local/bin/${PKG}")" in
            "/usr/local/opt/${PKG}/"*)
                # Homebrew uses the same directory on Intel Macs.
                if [ -f "/usr/local/opt/${PKG}/.getapp-installed" ]; then
                    log "An older system-wide install remains. Remove it with: sudo getapp uninstall ${APP}"
                fi
                ;;
        esac
    fi
}

macos_install_notes() {
    [ "$DRY_RUN" = false ] || return 0
    case ":${PATH}:" in
        *":${BIN_DIR}:"*) ;;
        *) log "Add ${BIN_DIR} to your PATH: echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.zprofile" ;;
    esac
    macos_legacy_note
}
