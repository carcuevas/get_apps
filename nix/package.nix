{
  nixpkgs,
  app,
  version,
  archive,
}:
let
  pkgs = import (builtins.getFlake nixpkgs).outPath {
    system = builtins.currentSystem;
    config.allowUnfreePredicate = pkg: builtins.elem (pkgs.lib.getName pkg) [ "winbox" "1password" ];
  };
  # GetApps already downloaded the vendor payload. Import that file into the store.
  src = builtins.path {
    path = /. + archive;
    name = builtins.baseNameOf archive;
  };
  vendorCli = pname: executable: pkgs.stdenvNoCC.mkDerivation {
    inherit pname version src;
    nativeBuildInputs = [ pkgs.unzip ];
    sourceRoot = ".";
    installPhase = ''
      runHook preInstall
      install -Dm755 ${executable} "$out/bin/${pname}"
      runHook postInstall
    '';
  };
  isAppImage = pkgs.lib.hasSuffix ".AppImage" (builtins.baseNameOf archive);
  appimageEnv = import ./appimage-env.nix { inherit pkgs; };
  # Run an unpacked vendor Electron build inside the same FHS environment
  # appimageTools gives AppImages. ARM64 vendors ship tarballs or .debs instead.
  electronDir = { pname, unpack, executable, extraPkgs }:
    let
      contents = pkgs.runCommand "${pname}-${version}-contents" {
        nativeBuildInputs = [ pkgs.dpkg ];
      } ''
        mkdir -p "$out"
        ${unpack}
        test -x "$out/${executable}"
      '';
    in
    appimageEnv {
      inherit pname version extraPkgs;
      runScript = "${contents}/${executable}";
    };
  packages = {
    "1password" = pkgs._1password-gui.overrideAttrs (_: {
      inherit version src;
    });
    bitwarden =
      let extraPkgs = pkgs: [ pkgs.libnotify pkgs.pcsclite ];
      in
      if isAppImage then
        pkgs.appimageTools.wrapType2 {
          pname = "bitwarden";
          inherit version src extraPkgs;
        }
      else
        # ARM64: the release tarball unpacks flat with the binary at the top.
        electronDir {
          pname = "bitwarden";
          unpack = ''tar -xzf ${src} -C "$out"'';
          executable = "bitwarden";
          inherit extraPkgs;
        };
    boosteroid = import ./boosteroid.nix { inherit pkgs; };
    ferdium =
      let extraPkgs = pkgs: [ pkgs.nss pkgs.alsa-lib ];
      in
      if isAppImage then
        pkgs.appimageTools.wrapType2 {
          pname = "ferdium";
          inherit version src extraPkgs;
        }
      else
        # ARM64: only a .deb is published; the app lives under /opt/Ferdium.
        electronDir {
          pname = "ferdium";
          unpack = ''dpkg-deb -x ${src} "$out"'';
          executable = "opt/Ferdium/ferdium";
          inherit extraPkgs;
        };
    keepassxc = import ./keepassxc.nix { inherit pkgs appimageEnv version src; };
    logcli = vendorCli "logcli" "logcli-linux-${if pkgs.stdenv.hostPlatform.isAarch64 then "arm64" else "amd64"}";
    pritunl-client = import ./pritunl-client.nix { inherit pkgs version src; };
    pritunl-desktop = import ./pritunl-client.nix { inherit pkgs version src; desktop = true; };
    # Third-party Electron Slack client; upstream only publishes an ARM64 AppImage.
    slacky = pkgs.appimageTools.wrapType2 {
      pname = "slacky";
      inherit version src;
      extraPkgs = pkgs: [ pkgs.nss pkgs.alsa-lib pkgs.libnotify pkgs.libsecret ];
    };
    terraform = vendorCli "terraform" "terraform";
    winbox =
      if pkgs.stdenv.hostPlatform.isAarch64 then
        import ./winbox-box64.nix { inherit pkgs version src; }
      else
        pkgs.winbox4.overrideAttrs (_: {
          inherit version src;
        });
  };
in
packages.${app}
