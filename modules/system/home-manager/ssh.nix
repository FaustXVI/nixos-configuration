{ config, lib, ... }:
let
  cfg = config.xadetComputer.llmTunnel;
in
{
  programs.ssh = {
    enable = true;
    # Take full control of defaults instead of HM's deprecated defaults.
    enableDefaultConfig = false;
    # Optional, machine-local work hosts. ssh merges these only when present
    # (a missing Include is silently skipped) and expands "~"; the file lives
    # outside this repo so it is never committed.
    includes = [ "~/.ssh/config.d/*.conf" ];
    settings = {
      "*" = {
        StrictHostKeyChecking = "accept-new";
      };
    } // lib.optionalAttrs cfg.enable {
      nas = {
        HostName = cfg.nasHost;
        User = cfg.nasUser;
      };
      desktop-home-lan = {
        HostName = cfg.desktopLanIp;
        User = "xadet";
      };
      desktop-home-jump = {
        HostName = cfg.desktopLanIp;
        User = "xadet";
        ProxyJump = "nas";
      };
    };
  };
}
