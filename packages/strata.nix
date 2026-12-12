{ pkgs, ... }:
let
  version = "0.2.29";
  controlVersion = "0.1.78";
  src = pkgs.fetchurl {
    url = "https://github.com/Niko1221/Strata/releases/download/v${version}/strata-control-${controlVersion}-linux-x86_64.tar.gz";
    hash = "sha256-WyQKY7ME7xX10C63mX/0o6WKqgFnW0Et50JD2fFp6qg=";
  };

  python = pkgs.python312.withPackages (ps: [
    ps.numpy
    ps.jinja2
    ps.regex
    ps.pyyaml
    ps.tqdm
    ps.requests
    ps.pillow
    ps.psutil
    ps.zstandard
    ps.certifi
    ps.truststore
    ps.charset-normalizer
    ps.idna
    ps.urllib3
    ps.markupsafe
    # Optional: terminal monitor (`strata monitor`)
    ps.textual
  ]);

  strata-src = pkgs.stdenvNoCC.mkDerivation {
    pname = "strata-src";
    inherit version;
    dontUnpack = true;
    dontBuild = true;
    installPhase = ''
      mkdir -p $out/share/strata
      tar -xzf ${src} -C $out/share/strata
      rm -rf $out/share/strata/python
    '';
  };

  runStrata = pkgs.writeShellScript "strata-run" ''
    export PYTHONNOUSERSITE=1
    exec ${python}/bin/python3 ${strata-src}/share/strata/strata.py "$@"
  '';
in
pkgs.buildFHSEnv {
  name = "strata";
  pname = "strata";
  inherit version;

  # Strata downloads its engine binary at runtime; that binary is not
  # Nix-patched, so we run the CLI inside an FHS env to provide a standard
  # dynamic linker and common runtime libraries.
  targetPkgs = pkgs: [
    pkgs.stdenv.cc.cc.lib
    pkgs.zlib
    pkgs.openssl
    pkgs.curl
    pkgs.libxml2
    pkgs.elfutils
    pkgs.numactl
    pkgs.glib
    pkgs.libGL
    pkgs.libdrm
    pkgs.mesa
    pkgs.vulkan-loader
    pkgs.libxcrypt
    pkgs.expat
    # common runtime deps for downloaded GPU engines
    pkgs.ocl-icd
    pkgs.libgcc
  ];

  # Provide a writable /run and expose NixOS GPU drivers at the conventional
  # /run/opengl-driver path. On NixOS /run/opengl-driver is a symlink; mounting
  # over a symlink destination fails, so we mount into a fresh tmpfs /run.
  extraBwrapArgs = [
    "--tmpfs" "/run"
    "--ro-bind-try" "/run/opengl-driver" "/run/opengl-driver"
    "--ro-bind-try" "/run/opengl-driver-32" "/run/opengl-driver-32"
  ];

  runScript = "${runStrata}";

  meta = with pkgs.lib; {
    description = "Strata terminal control plane for running local Strata inference servers (FHS-wrapped for runtime-downloaded engines)";
    homepage = "https://github.com/Niko1221/Strata";
    license = licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "strata";
  };
}
