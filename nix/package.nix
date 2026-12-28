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
  packages = {
    "1password" = pkgs._1password-gui.overrideAttrs (_: {
      inherit version src;
    });
    bitwarden = pkgs.appimageTools.wrapType2 {
      pname = "bitwarden";
      inherit version src;
      extraPkgs = pkgs: [ pkgs.libnotify pkgs.pcsclite ];
    };
    boosteroid = import ./boosteroid.nix { inherit pkgs; };
    ferdium = pkgs.appimageTools.wrapType2 {
      pname = "ferdium";
      inherit version src;
      extraPkgs = pkgs: [ pkgs.nss pkgs.alsa-lib ];
    };
    keepassxc = import ./keepassxc.nix { inherit pkgs version src; };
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
    winbox = pkgs.winbox4.overrideAttrs (_: {
      inherit version src;
    });
  };
in
packages.${app}
