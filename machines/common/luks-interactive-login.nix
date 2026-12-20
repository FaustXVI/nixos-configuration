{ device, pkgs, ... }:
{
  disko.devices = {
    disk = {
      main = {
        inherit device;
        type = "disk";
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              size = "500M";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                mountOptions = [ "umask=0077" ];
              };
            };
            encryptedSwap = {
              size = "6G";
              content = {
                type = "swap";
                randomEncryption = true;
                resumeDevice = true;
              };
            };
            luks = {
              size = "100%";
              content = {
                type = "luks";
                name = "crypted";
                settings = {
                    allowDiscards = true;
                    crypttabExtraOpts = [
                        "fido2-device=auto"
                        "token-timeout=10"
                    ];
                };
                askPassword = true;
                content = {
                  type = "filesystem";
                  format = "ext4";
                  mountpoint = "/";
                };
              };
            };
          };
        };
      };
    };
  };
  virtualisation.vmVariant = {
    disko.devices.disk.main.content.partitions = {
      encryptedSwap.content = pkgs.lib.mkForce {
        type = "swap";
      };
      luks.content = pkgs.lib.mkForce {
        type = "filesystem";
        format = "ext4";
        mountpoint = "/";
      };
    };
  };
}
