{ mylib, pkgs, ... }:
let
  llama-server = pkgs.lib.getExe' pkgs.llama-cpp-rocm "llama-server";
  whisper-server = pkgs.lib.getExe' pkgs.whisper-cpp-vulkan "whisper-server";
in
{
  config = mylib.mkIfComputerHasPurpose "llm" {
    services = {
      llama-swap = {
        enable = true;
        openFirewall = true;
        port = 11434;
        listenAddress = "0.0.0.0";
        settings = {
          healthCheckTimeout = 60; # Give the server 60s to boot before timing out
          startPort = 10001; # Ports automatically increment from here for ${PORT}

          models =
            let
              general = pkgs.fetchurl {
                url = "https://huggingface.co/unsloth/Qwen3.6-35B-A3B-GGUF/resolve/main/Qwen3.6-35B-A3B-UD-Q4_K_M.gguf?download=true";
                hash = "sha256-rA4sEYngVfqjbv82FYDnnFvW+Odr/7TOVH8WfVPjGmE=";
              };
              medium = pkgs.fetchurl {
                url = "https://huggingface.co/unsloth/Qwen3.5-9B-GGUF/resolve/main/Qwen3.5-9B-UD-Q8_K_XL.gguf?download=true";
                hash = "sha256-LE4I4OcsaNjBg1om9b5AdYlN+epb6cwgokZRev1qDLY=";
              };
              coder = pkgs.fetchurl {
                url = "https://huggingface.co/unsloth/Qwen3-Coder-30B-A3B-Instruct-GGUF/resolve/main/Qwen3-Coder-30B-A3B-Instruct-UD-Q4_K_XL.gguf?download=true";
                hash = "sha256-KEGqMU2RZDSGDPuJkDR1KNzf5cNQ28udFGHb7oj/JTM=";
              };
              fast = pkgs.fetchurl {
                url = "https://huggingface.co/unsloth/gemma-4-E4B-it-GGUF/resolve/main/gemma-4-E4B-it-UD-Q8_K_XL.gguf?download=true";
                hash = "sha256-b4NXjMRnk/PVYpDoPR/Id9CelO59sbS2w5ek8As4yIk=";
              };
              cleaner = pkgs.fetchurl {
                url = "https://huggingface.co/unsloth/Qwen3.5-9B-MTP-GGUF/resolve/main/Qwen3.5-9B-UD-Q4_K_XL.gguf?download=true";
                hash = "sha256-Ni+FotfbwCWekm1awzyg0PF/03U0ltZb/SEGOEySnT8=";
              };
              whisper = pkgs.fetchurl {
                url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3.bin";
                hash = "sha256-ZNGCtEC5jVIDxPm9VBVE2ExgUZbE97hF36EfsjWU0eI=";
                #url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin";
                #hash = "sha256-OUIhcJzVrR9AxG5gMcphvOiJMebgiMGIKUxtWlX/p+I=";
              };
            in
            {
              "general" = {
                cmd = "${llama-server} --port \${PORT} -m ${general} -c 131072 -fa on -ngl 999 --n-cpu-moe 24 -t 12 -b 2048 -ub 2048 -ctk q8_0 -ctv q8_0 --no-mmap --jinja";
              };
              "coder" = {
                cmd = "${llama-server} --port \${PORT} -m ${coder} -c 65536 -fa on -ngl 999 --n-cpu-moe 24 -t 12 -b 2048 -ub 2048 -ctk q8_0 -ctv q8_0 --no-mmap --jinja";
              };
              "medium" = {
                cmd = "${llama-server} --port \${PORT} -m ${medium} -c 131072 -fa on -ngl 999 -b 2048 -ub 2048 -ctk q8_0 -ctv q8_0 --no-mmap --jinja";
              };
              "fast" = {
                cmd = "${llama-server} --port \${PORT} -m ${fast} -c 131072 -fa on -ngl 999 --no-mmap --jinja";
              };
              "cleaner" = {
                cmd = ''${llama-server} --port ''${PORT} -m ${cleaner} -c 16384 -ngl 999 --no-webui --spec-type draft-mtp --spec-draft-n-max 6 -fa on -np 1 --chat-template-kwargs '{"enable_thinking":false}' '';
              };
              "whisper" = {
                cmd = ''${whisper-server} --port ''${PORT} -m ${whisper} -l auto --inference-path /v1/audio/transcriptions '';
                proxy = ''http://127.0.0.1:''${PORT}'';
                checkEndpoint = "/";
              };
            };
          groups = {
            "dictation" = {
              swap = false; # Do NOT unload one when calling the other
              exclusive = true; # Unload other heavy LLMs if needed when dictation starts
              members = [
                "whisper"
                "cleaner"
              ];
            };
          };
        };
      };
      open-webui = {
        enable = true;
        port = 1337;
        host = "0.0.0.0";
        openFirewall = true;
      };
    };
    systemd.services.llama-swap.serviceConfig.ProcSubset = pkgs.lib.mkForce "all";
    virtualisation.vmVariant = {
      services = {
        open-webui = {
          enable = pkgs.lib.mkForce false;
        };
        llama-swap = {
          enable = pkgs.lib.mkForce false;
        };
      };
    };
  };
}
