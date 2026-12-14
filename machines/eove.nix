{ config, pkgs, inputs, ... }:

let
  laptop = "eDP-1";
  LG = "DP-1";
  Samsung = "DP-2";
  suitable_disk = builtins.head (builtins.filter (d: d ? "bus_type" && ! builtins.any (s: s == "usb") d.class_list) config.facter.report.hardware.disk);
  device = suitable_disk.unix_device_name;
in
{
  imports =
    [
      (import ./common/luks-interactive-login.nix { inherit device pkgs; })
    ];
  facter.reportPath = ./facter-eove.json;


  xadetComputer = {
    type = "laptop";
    # Apps see the LLM as local; the tunnel service forwards these ports to the desktop.
    llmHost = "127.0.0.1";
    llmTunnel = {
      enable = true;
      desktopLanIp = "192.168.1.80";
      nasHost = "xavier.detant.fr";
      nasUser = "xadet";
    };
    purposes = [
      "work"
      "home-office"
      "gaming"
#      "3dPrinting" 
    ];
  };

  system.stateVersion = "24.11";

  boot = {
    loader.systemd-boot.enable = pkgs.lib.mkForce (! config.boot.lanzaboote.enable);

    lanzaboote = {
      enable = true;
      pkiBundle = "/var/lib/sbctl";
      autoGenerateKeys.enable = true;
      autoEnrollKeys = {
        enable = true;
        autoReboot = true;
      };
    };
  };

}
