{ pkgs, mylib, ... }@args:
{
  imports = mylib.importAllWith args ./.;
  xdg.configFile."direnv/direnvrc".source = ./direnvrc;
  programs = {
    direnv = {
      enable = true;
      nix-direnv = {
        enable = true;
      };
    };
    bat = {
      enable = true;
      extraPackages = with pkgs.bat-extras; [ batman batgrep ];
    };
    btop = {
      enable = true;
    };
    lsd = {
      enable = true;
    };
    #fzf = {
    #  enable = true;
    #};
    navi = {
      enable = true;
      settings = {
        cheats = {
          paths = with pkgs.lib;
            map (n: "${pkgs.inputs.${n}}") (
              filter (strings.hasPrefix "navi-") (attrNames pkgs.inputs));
        };
      };
    };
    readline = {
      enable = true;
    };
    ripgrep = {
      enable = true;
    };
    ripgrep-all = {
      enable = true;
    };
    fd = {
      enable = true;
    };
    zoxide = {
      enable = true;
      options = [ "--cmd cd" ];
    };
    yazi = {
      enable = true;
      shellWrapperName = "y";
    };
    atuin = {
      enable = true;
      flags = [ "--disable-ai" "--disable-up-arrow" ];
      settings = {
        search_mode = "fuzzy";
        filter_mode_shell_up_key_binding = "session";
        search = {
          filters = [ "global" "directory" "session" ];
        };
      };
    };
  };

  home = {
    shellAliases = {
      cat = "bat";
      top = "btop";
      diff = "delta";
      ".." = "cd ..";
      "..." = "cd ../..";
      #      ls = "lsd";
      #      ll = "lsd -l";
      #      la = "lsd -a";
      #      lla = "lsd -la";
      man = "batman";
      grep = "rga";
      bgrep = "batgrep";
    };
    packages = with pkgs; [
      entr
    ];
  };
}
