{ pkgs, version, src }:
let
  pname = "keepassxc";
  desktopFile = "org.keepassxc.KeePassXC.desktop";
  contents = pkgs.appimageTools.extract { inherit pname version src; };
  icon = "${contents}/usr/share/icons/hicolor/256x256/apps/keepassxc.png";
  # The upstream AppRun writes desktop files that point at the raw AppImage.
  # Use the bundled executable and Qt plugins inside the Nix AppImage environment.
  launcher = pkgs.writeShellScript pname ''
    if [ "$EUID" -eq 0 ]; then
      echo "Run KeePassXC as your regular user." >&2
      exit 1
    fi

    unset QT_PLUGIN_PATH QT_QPA_PLATFORM_PLUGIN_PATH
    if [ -n "''${WAYLAND_DISPLAY:-}" ] && [ -z "''${QT_QPA_PLATFORM:-}" ]; then
      export QT_QPA_PLATFORM='wayland;xcb'
    fi
    exec "${contents}/usr/bin/keepassxc" "$@"
  '';
in
pkgs.appimageTools.wrapAppImage {
  inherit pname version;
  src = contents;
  runScript = toString launcher;
  extraInstallCommands = ''
    test -x ${contents}/usr/bin/keepassxc
    test -r ${icon}
    install -Dm644 ${contents}/usr/share/applications/${desktopFile} \
      "$out/share/applications/${desktopFile}"
    substituteInPlace "$out/share/applications/${desktopFile}" \
      --replace-fail 'Exec=keepassxc' "Exec=$out/bin/keepassxc" \
      --replace-fail 'Icon=keepassxc' 'Icon=${icon}'
  '';
}
