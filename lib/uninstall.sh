# shellcheck shell=bash

remove_install_path() {
    local path="$1"
    [ -e "$path" ] || [ -L "$path" ] || return 0
    if [ "$DRY_RUN" = true ]; then
        dlog "Remove ${path}"
    elif [ -d "$path" ] && [ ! -L "$path" ]; then
        rm -r -- "$path"
    else
        rm -f -- "$path"
    fi
    removed=true
}

uninstall_user_package() {
    local current="$1" launcher="$2" desktop="${DESKTOP_DIR}/${NIXOS_DESKTOP_ID:-${PKG}.desktop}"
    local target desktop_target executable="${NIXOS_EXEC_FILE:-}"

    if [ "$portable" = true ]; then
        executable="$PKG"
    fi

    target=$(readlink "$launcher") || target=""
    if [ -n "$executable" ] && [ "$target" = "${current}/bin/${executable}" ]; then
        remove_install_path "$launcher"
    fi

    desktop_target=$(readlink "$desktop") || desktop_target=""
    if [ "$portable" = true ] && [ "$desktop_target" = "${current}/${PKG}.desktop" ]; then
        remove_install_path "$desktop"
    elif [ -n "${NIXOS_DESKTOP_FILE:-}" ] &&
        [ "$desktop_target" = "${current}/share/applications/${NIXOS_DESKTOP_FILE}" ]; then
        remove_install_path "$desktop"
    elif [ -f "$desktop" ] && [ ! -L "$desktop" ] && [ -f "${LIB_DIR}/${PKG}.desktop" ] &&
        cmp -s "$desktop" <(write_user_desktop_entry "$launcher"); then
        remove_install_path "$desktop"
    fi

    if [ "${NEEDS_DESKTOP:-false}" = true ] && [ "$portable" = false ] &&
        [ -z "${NIXOS_DESKTOP_FILE:-}" ]; then
        local icon="${DATA_HOME}/icons/hicolor/256x256/apps/getapp-${PKG}.png"
        if [ -f "$icon" ] || [ -L "$icon" ]; then
            remove_install_path "$icon"
        fi
    fi
    if [ -L "$current" ]; then
        remove_install_path "$current"
    fi
    if [ "$portable" = true ] && [ -d "${current}-releases" ] && [ ! -L "${current}-releases" ]; then
        remove_install_path "${current}-releases"
    fi
}

uninstall_native_package() {
    local current="$1" launcher="$2" target active release version executable_path
    local launcher_matches=false

    target=$(readlink "$launcher") || target=""
    executable_path=${EXEC_FILE:-}
    case "$target" in
        "${current}/${EXEC_FILE:-}") launcher_matches=true ;;
        "${current}/"*.app/Contents/MacOS/*)
            if [ "$OS" = macos ]; then
                executable_path=${target#"${current}/"}
                launcher_matches=true
            fi
            ;;
    esac

    active=$(readlink "$current") || active=""
    if [ -L "$current" ]; then
        version=${active#"${current}_"}
        [[ "$active" = "${current}_"* && "$version" =~ ^[[:alnum:]][[:alnum:].+_-]*$ ]] || return 0
    fi

    if { [ "$launcher_matches" = true ] || [ -n "$active" ]; } &&
        [ "$OS" = linux ] && [ "${NEEDS_DESKTOP:-false}" = true ]; then
        local desktop="${DESKTOP_DIR}/${PKG}.desktop" template="${LIB_DIR}/${PKG}.desktop"
        if [ -f "$desktop" ] && [ ! -L "$desktop" ]; then
            if [ -f "$template" ] && cmp -s "$desktop" "$template"; then
                remove_install_path "$desktop"
            elif [ ! -f "$template" ] && cmp -s "$desktop" <(sed "s/_APP_/${PKG}/g" "${LIB_DIR}/_APP_.desktop"); then
                remove_install_path "$desktop"
            fi
        fi
        if [ "$PKG" = code ]; then
            desktop="${DESKTOP_DIR}/visual-studio-code-url-handler.desktop"
            if [ -f "$desktop" ] && [ ! -L "$desktop" ] &&
                cmp -s "$desktop" "${LIB_DIR}/visual-studio-code-url-handler.desktop"; then
                remove_install_path "$desktop"
            fi
        fi
    fi

    if [ "${VERSIONED:-true}" = true ]; then
        for release in "${current}_"*; do
            version=${release#"${current}_"}
            [[ "$version" =~ ^[[:alnum:]][[:alnum:].+_-]*$ ]] || continue
            [ -d "$release" ] && [ ! -L "$release" ] || continue
            if [ "$release" = "$active" ] || [ -f "${release}/.getapp-installed" ]; then
                remove_install_path "$release"
            fi
        done
    fi
    if [ -L "$current" ] || [ -f "${current}/.getapp-installed" ] ||
        { [ "$launcher_matches" = true ] && [ -n "$executable_path" ] && [ -x "${current}/${executable_path}" ]; }; then
        remove_install_path "$current"
    fi
    if [ "$launcher_matches" = true ]; then
        remove_install_path "$launcher"
    fi
}

uninstall_app() (
    local portable=false removed=false
    if declare -f install_portable &>/dev/null; then
        portable=true
        set_user_install_paths
    fi

    # Root on a regular distro can only mean an older install under /opt.
    if has_linux_arm64_installer && { [ "$BACKEND" = nixos ] || [ "$EUID" -ne 0 ]; }; then
        set_user_install_paths
        if [ "$DRY_RUN" = false ]; then
            [ "$EUID" -ne 0 ] || die "Run getapp uninstall as your regular user."
            if [ -d "$INSTALL_BASE" ]; then
                lock_user_package
            fi
        fi
        uninstall_linux_arm64
    elif [ "$BACKEND" = nixos ] || [ "$portable" = true ]; then
        if [ "$DRY_RUN" = false ]; then
            [ "$EUID" -ne 0 ] || die "Run getapp uninstall as your regular user."
            if [ -d "$INSTALL_BASE" ]; then
                lock_user_package
            fi
        fi
        uninstall_user_package "${INSTALL_BASE}/${PKG}" "${BIN_DIR}/${PKG}"
    elif [ "$OS" = macos ] && [ "$EUID" -ne 0 ] && [ -n "${MACOS_APP:-}" ]; then
        uninstall_macos_app
    else
        uninstall_native_package "${INSTALL_BASE}/${PKG}" "${BIN_DIR}/${PKG}"
    fi

    if [ "$removed" = false ]; then
        log "No GetApps installation found for ${APP}."
    elif [ "$DRY_RUN" = false ]; then
        log "Uninstalled ${APP}."
    fi
    if [ "$OS" = macos ] && [ "$EUID" -ne 0 ]; then
        macos_legacy_note
    fi
)
