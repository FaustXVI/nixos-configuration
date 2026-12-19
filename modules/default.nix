{ lib, pkgs, config, ... }@args:
with lib;
let
  mylib = import ./utils.nix args;
in
{
  imports = mylib.importAllFilteredWith (n: n != "utils.nix") (args // { inherit mylib; }) ./.;
  options = {
    xadetComputer = {
      type = mkOption {
        type = with types; enum mylib.computerTypes;
      };
      purposes = mkOption {
        type = with types; listOf (enum mylib.purposesTypes);
      };
      llmHost = mkOption {
        type = types.str;
        description = "Address of the machine running llama-swap (local LLM host)";
      };
      llmTunnel = mkOption {
        type = types.submodule {
          options = {
            enable = mkOption {
              type = types.bool;
              default = false;
              description = "Enable the auto-reconnecting SSH tunnel to the LLM host (laptop only)";
            };
            desktopLanIp = mkOption {
              type = types.str;
              description = "LAN IP of the desktop LLM host (direct target at home)";
            };
            nasHost = mkOption {
              type = types.str;
              description = "Hostname of the always-on NAS used as SSH jump host when traveling";
            };
            nasUser = mkOption {
              type = types.str;
              description = "SSH user on the NAS jump host";
            };
          };
        };
        default = { };
        description = "SSH tunnel reaching the LLM host (desktop) remotely via the NAS";
      };
    };
  };
  config = {
    assertions = [
      {
        assertion = length (filter (p: p == "work" || p == "perso") config.xadetComputer.purposes) == 1;
        message = "a machine must have exactly one of the 'work' or 'perso' purposes (it owns sops.secrets.password)";
      }
    ];
  };
}
