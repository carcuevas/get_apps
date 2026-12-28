# MikroTik publishes WinBox for Linux only as x86_64. On ARM64 run that binary
# through box64, which forwards the X11/xcb/GL/font calls to native ARM64 libraries.
{ pkgs, version, src }:
let
  contents = pkgs.runCommand "winbox-${version}-x86_64" {
    nativeBuildInputs = [ pkgs.unzip ];
  } ''
    mkdir -p "$out"
    unzip -q ${src} -d "$out"
    chmod 755 "$out/WinBox"
  '';
  fhs = pkgs.buildFHSEnv {
    pname = "winbox";
    inherit version;
    targetPkgs = p: [
      p.box64
      p.dbus
      p.fontconfig
      p.freetype
      p.libGL
      p.libglvnd
      p.libxkbcommon
      p.zlib
      (p.libxcb or p.xorg.libxcb)
      (p.libx11 or p.xorg.libX11)
      (p.libxcb-wm or p.xorg.xcbutilwm)
      (p.libxcb-image or p.xorg.xcbutilimage)
      (p.libxcb-keysyms or p.xorg.xcbutilkeysyms)
      (p.libxcb-render-util or p.xorg.xcbutilrenderutil)
    ];
    runScript = pkgs.writeShellScript "winbox" ''
      exec box64 ${contents}/WinBox "$@"
    '';
  };
in
# GetApps links the launcher as bin/WinBox, matching the nixpkgs winbox4 layout.
pkgs.symlinkJoin {
  name = "winbox-${version}";
  paths = [ fhs ];
  postBuild = ''
    ln -s winbox "$out/bin/WinBox"
  '';
}
