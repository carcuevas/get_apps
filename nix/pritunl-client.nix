{ pkgs, version, src, desktop ? false }:

let
  # Upstream publishes no ARM64 Linux binaries. There, src is the tagged source.
  fromSource = pkgs.stdenv.hostPlatform.isAarch64;

  vendorHashes = {
    "1.4.4823.50" = {
      cli = "sha256-2QR6WDg/y4fScK5Z/Z+M3H8G5Rlwi2RlrkhNBv6mYM0=";
      service = "sha256-hmsajoaz1s1zDnhFQ91M+LotkotLr7ON3haclDakjko=";
    };
  }.${version} or (throw "No Go vendor hashes for Pritunl ${version}");

  buildFromSource = modRoot: name: pkgs.buildGoModule {
    pname = name;
    inherit version src modRoot;
    vendorHash = vendorHashes.${modRoot};
    postInstall = ''
      mv "$out/bin/${modRoot}" "$out/bin/${name}"
    '';
  };

  sourceBinaries = pkgs.symlinkJoin {
    name = "pritunl-client-binaries-${version}";
    paths = [ (buildFromSource "service" "pritunl-client-service") ]
      ++ pkgs.lib.optional (!desktop) (buildFromSource "cli" "pritunl-client");
  };

  vendorBinaries = pkgs.stdenv.mkDerivation {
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

  binaries = if fromSource then sourceBinaries else vendorBinaries;

  # The daemon generates VPN hooks that use conventional Linux paths.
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
      ${if fromSource then ''
        # The source tree carries the same prebuilt UI as the vendor package.
        tar -xzf "$src" --strip-components=1
        app=client
        desktop_file=resources_linux/pritunl-client-electron.desktop
        icon=resources_linux/icons/scalable/apps/pritunl_client_electron.svg
      '' else ''
        app=usr/lib/pritunl_client_electron/resources/app
        desktop_file=usr/share/applications/pritunl-client-electron.desktop
        icon=usr/share/icons/hicolor/scalable/apps/pritunl_client_electron.svg
        tar --zstd -xf "$src" "$app" "$desktop_file" "$icon"
      ''}
      mkdir -p "$out/lib" "$out/share/applications"
      mv "$app" "$out/lib/pritunl-desktop"
      install -Dm644 "$icon" \
        "$out/share/icons/pritunl-desktop.svg"
      makeWrapper ${pkgs.electron}/bin/electron "$out/bin/pritunl-desktop" \
        --add-flags "$out/lib/pritunl-desktop" \
        --prefix PATH : ${pkgs.lib.makeBinPath [ pkgs.xdg-utils ]}
      substitute "$desktop_file" \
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
