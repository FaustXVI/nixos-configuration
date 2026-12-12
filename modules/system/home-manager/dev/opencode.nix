{ config, pkgs, ... }:
{
  programs.opencode = {
    enable = true;
    context = ./AGENTS.md;
    skills = ./skills;
    commands = ./commands;
    agents = ./agents;
    package = pkgs.inputs.llm-agents.packages."${config.nixpkgs.localSystem.system}".opencode;
    settings = {
      model = pkgs.lib.mkDefault "llama-cpp/general";
      default_agent = "typist";
      provider = {
        llama-cpp = {
          npm = "@ai-sdk/openai-compatible";
          name = "llama.cpp (local)";
          options = {
            baseURL = "http://${config.xadetComputer.llmHost}:11434/v1";
            timeout = false;
          };
          models = {
            general = {
              name = "general";
              tool_call = true;
              limit = {
                context = 131072;
                output = 81920;
              };
            };
            cleaner = {
              name = "cleaner";
            };
          };
        };
      };
    };
  };
}
