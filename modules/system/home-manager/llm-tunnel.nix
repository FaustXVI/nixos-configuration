{ config, pkgs, lib, ... }:
let
  cfg = config.xadetComputer.llmTunnel;
  ssh = lib.getExe pkgs.openssh;

  # Re-evaluated on every systemd restart, so the direct-vs-jump choice converges
  # to direct the moment the desktop is reachable on the LAN (e.g. after it boots).
  tunnelScript = pkgs.writeShellScript "llm-tunnel" ''
    set -eu

    # Prefer a direct LAN connection to the desktop; fall back to the NAS jump
    # when the desktop is not directly reachable (e.g. while traveling).
    if ${ssh} -o ConnectTimeout=3 -o BatchMode=yes desktop-home-lan true 2>/dev/null; then
      target="desktop-home-lan"
    else
      target="desktop-home-jump"
    fi

    exec ${ssh} -N \
      -o ExitOnForwardFailure=yes \
      -o ServerAliveInterval=15 \
      -o ServerAliveCountMax=3 \
      -L 11434:127.0.0.1:11434 \
      -L 1337:127.0.0.1:1337 \
      "$target"
  '';
in
lib.mkIf cfg.enable {
  systemd.user.services.llm-tunnel = {
    Unit = {
      Description = "SSH tunnel to LLM host (direct LAN, NAS jump fallback)";
    };
    Service = {
      ExecStart = tunnelScript;
      Restart = "always";
      RestartSec = 3;
    };
    Install.WantedBy = [ "default.target" ];
  };
}
