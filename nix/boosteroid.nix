{ pkgs }:

assert pkgs.stdenv.hostPlatform.system == "x86_64-linux";

pkgs.buildFHSEnv {
  name = "boosteroid";
  chdirToPwd = false;

  targetPkgs = pkgs: with pkgs; [
    numactl
    libpulseaudio
    alsa-lib
    libva
    libvdpau
    libglvnd
    libx11
    libxcb
    libxcb-wm
    libxcb-image
    libxcb-keysyms
    libxcb-render-util
    libxfixes
    libxi
    libxkbcommon
    wayland
    udev
    libusb1
    libevdev
    fontconfig
    freetype
    pcre2
    dbus
  ]; # The FHS base also includes glibc, libstdc++ and xz.

  extraPreBwrapCmds = ''
    if [ "$EUID" -eq 0 ]; then
      echo "Run Boosteroid as your regular user." >&2
      exit 1
    fi
  '';

  runScript = pkgs.writeShellScript "boosteroid-run" ''
    # Use the host graphics driver closure, including Mesa's radeonsi VA driver.
    if [ -d /run/opengl-driver/lib ]; then
      export LD_LIBRARY_PATH="/run/opengl-driver/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      export LIBGL_DRIVERS_PATH="''${LIBGL_DRIVERS_PATH:-/run/opengl-driver/lib/dri}"
      export LIBVA_DRIVERS_PATH="''${LIBVA_DRIVERS_PATH:-/run/opengl-driver/lib/dri}"
      export VDPAU_DRIVER_PATH="''${VDPAU_DRIVER_PATH:-/run/opengl-driver/lib/vdpau}"
      export __EGL_VENDOR_LIBRARY_DIRS="''${__EGL_VENDOR_LIBRARY_DIRS:-/run/opengl-driver/share/glvnd/egl_vendor.d}"
    fi

    # GetApps passes the private release directory. Boosteroid needs to write
    # beside its executable and its RUNPATH includes the working directory.
    cd -- "''${1:?Missing Boosteroid application directory}" || exit 1
    shift
    exec ./Boosteroid "$@"
  '';
}
