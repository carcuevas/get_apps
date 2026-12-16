{ pkgs, version, src, desktop ? false }:

let
  binaries = pkgs.stdenv.mkDerivation {
    pname = "pritunl-client-binaries";
    inherit version src;
    nativeBuildInputs = [ pkgs.autoPatchelfHook pkgs.zstd ];
    dontUnpack = true;
    dontBuild = true;
    dontStrip = true;

    installPhase = ''
      runHook preInstall
      tar --zstd -xf "$src" usr/bin/pritunl-client-service ${pkgs.lib.optionalString (!desktop) "usr/bin/pritunl-client"}
      install -Dm755 usr/bin/pritunl-client-service "$out/bin/pritunl-client-service"
    '' + pkgs.lib.optionalString (!desktop) ''
      install -Dm755 usr/bin/pritunl-client "$out/bin/pritunl-client"
    '' + ''
      runHook postInstall
    '';
  };

  # The vendor daemon generates VPN hooks that use conventional Linux paths.
  daemon = pkgs.buildFHSEnv {
    name = "pritunl-client-service";
    runScript = "${binaries}/bin/pritunl-client-service";
    targetPkgs = p: with p; [
      coreutils
      gawk
      gnugrep
      gnused
      iproute2
      iptables
      networkmanager
      openresolv
      openvpn
      systemd
      which
      wireguard-tools
    ];
    dieWithParent = true;

    # Use the host policy and give OpenResolv access to its in-place output file.
    # The standard FHS resolver symlink points into a read-only host /etc mount.
    extraBuildCommands = ''
      rm "$out/etc/resolvconf.conf"
    '';
    extraPreBwrapCmds = ''
      etc_ignored+=(/etc/resolv.conf)
    '';
    extraBwrapArgs = [
      "--ro-bind-try /etc/resolvconf.conf /etc/resolvconf.conf"
      "--bind-try /etc/resolv.conf /etc/resolv.conf"
      # Keep the service's host networking capabilities across the mount namespace.
      "--cap-add ALL"
    ];
  };

  gui = pkgs.stdenvNoCC.mkDerivation {
    pname = "pritunl-desktop-gui";
    inherit version src;
    nativeBuildInputs = [ pkgs.makeWrapper pkgs.zstd ];
    dontUnpack = true;
    dontBuild = true;

    installPhase = ''
      runHook preInstall
      tar --zstd -xf "$src" usr/lib/pritunl_client_electron/resources/app \
        usr/share/applications/pritunl-client-electron.desktop \
        usr/share/icons/hicolor/scalable/apps/pritunl_client_electron.svg
      mkdir -p "$out/lib" "$out/share/applications"
      mv usr/lib/pritunl_client_electron/resources/app "$out/lib/pritunl-desktop"
      install -Dm644 usr/share/icons/hicolor/scalable/apps/pritunl_client_electron.svg \
        "$out/share/icons/pritunl-desktop.svg"
      makeWrapper ${pkgs.electron}/bin/electron "$out/bin/pritunl-desktop" \
        --add-flags "$out/lib/pritunl-desktop" \
        --prefix PATH : ${pkgs.lib.makeBinPath [ pkgs.xdg-utils ]}
      substitute usr/share/applications/pritunl-client-electron.desktop \
        "$out/share/applications/pritunl-client-electron.desktop" \
        --replace-fail /usr/lib/pritunl_client_electron/Pritunl "$out/bin/pritunl-desktop" \
        --replace-fail Icon=pritunl_client_electron "Icon=$out/share/icons/pritunl-desktop.svg"
      runHook postInstall
    '';
  };
in
pkgs.symlinkJoin {
  name = "pritunl-${if desktop then "desktop" else "client"}-${version}";
  paths = [ daemon ] ++ pkgs.lib.optional desktop gui;
  postBuild = pkgs.lib.optionalString (!desktop) ''
    ln -s ${binaries}/bin/pritunl-client "$out/bin/pritunl-client"
  '';
}
