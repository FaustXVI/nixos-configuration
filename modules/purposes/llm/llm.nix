{ mylib, pkgs, ... }:
let
  llama-server = pkgs.lib.getExe' pkgs.llama-cpp-rocm "llama-server";
  whisper-server = pkgs.lib.getExe' pkgs.whisper-cpp-vulkan "whisper-server";
  strata = pkgs.lib.getExe pkgs.strata;

  # Qwen4-35B-A3B (Unsloth UD-Q4_K_XL GGUF, 2 shards) downloaded by Nix.
  # Source: https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF
  strata-qwen4-35b-a3b-shard1 = pkgs.fetchurl {
    name = "Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf";
    url = "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf?download=true";
    hash = "sha256-339pnbkvSVDsggyJkl60DZEupqTD8DiGELN//oqUIeY=";
  };
  strata-qwen4-35b-a3b-shard2 = pkgs.fetchurl {
    name = "Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf";
    url = "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf?download=true";
    hash = "sha256-QZuThW55pvIzgWDZjTtrdQQsV3hq+SwwEEBbe4CNxLQ=";
  };
  strata-qwen4-35b-a3b = pkgs.linkFarm "qwen4-35b-a3b-ud-q4_k_xl" [
    { name = "Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf"; path = strata-qwen4-35b-a3b-shard1; }
    { name = "Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf"; path = strata-qwen4-35b-a3b-shard2; }
  ];

  strata-qwen4-35b-a3b-env = ''
    export PATH=${pkgs.coreutils}/bin:${pkgs.gnugrep}/bin:${pkgs.gnused}/bin:$PATH
    export HOME="''${HOME:-''${STATE_DIRECTORY:-/var/lib/llama-swap}}"
    export XDG_DATA_HOME="''${XDG_DATA_HOME:-$HOME/.local/share}"
    export XDG_CACHE_HOME="''${XDG_CACHE_HOME:-$HOME/.cache}"
    export XDG_STATE_HOME="''${XDG_STATE_HOME:-$HOME/.local/state}"
    export XDG_CONFIG_HOME="''${XDG_CONFIG_HOME:-$HOME/.config}"
    mkdir -p "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME" "$XDG_CONFIG_HOME"
    if [ -n "''${STRATA_DATA_DIR:-}" ]; then
      data="$STRATA_DATA_DIR"
    elif [ -n "''${STATE_DIRECTORY:-}" ]; then
      data="$STATE_DIRECTORY/strata-data"
    else
      data="$XDG_DATA_HOME/strata/Strata-data"
    fi
    export STRATA_DATA_DIR="$data"
    export STRATA_COMPONENTS_DIR="''${STRATA_COMPONENTS_DIR:-$XDG_DATA_HOME/strata/components}"
    mkdir -p "$data" "$STRATA_COMPONENTS_DIR"
    cfg_dir="''${STRATA_CONFIG_DIR:-$HOME/strata-generated}"
    mkdir -p "$cfg_dir"
    cfg="$cfg_dir/strata-qwen4-35b-a3b.json"
    cd "$HOME"
  '';

  # One-shot prep service script: downloads/prepares Strata engine+assets and writes the serve config.
  # Runs as a separate systemd service so llama-swap doesn't need a huge healthCheckTimeout.
  strata-qwen4-35b-a3b-prep = pkgs.writeShellScript "strata-qwen4-35b-a3b-prep" ''
    set -eu
    ${strata-qwen4-35b-a3b-env}

    find_asset() {
      name="$1"
      shift
      for p in "$@"; do
        [ -e "$p" ] && { printf '%s\n' "$p"; return 0; }
      done
      found=$(find "$data/models/qwen4-35b-a3b" -type f -name "$name" 2>/dev/null | head -n 1 || true)
      [ -n "$found" ] && { printf '%s\n' "$found"; return 0; }
      return 1
    }

    pack_dir="$data/packs/qwen4-35b-a3b-ud-q4_k_xl"
    tokenizer="$pack_dir/tokenizer"
    native=""
    profile=""
    mtp=""

    have_assets() {
      native=$(find_asset trunk40.gguf "$data/models/qwen4-35b-a3b/trunk40.gguf" "$data/models/qwen4-35b-a3b/prepared/UD-Q4_K_XL/trunk40.gguf") || return 1
      profile=$(find_asset expert-profile-40x256.bin "$data/models/qwen4-35b-a3b/expert-profile-40x256.bin" "$data/models/qwen4-35b-a3b/prepared/UD-Q4_K_XL/expert-profile-40x256.bin") || return 1
      [ -e "$tokenizer" ] || return 1
      mtp=$(find_asset mtp-rt "$data/models/qwen4-35b-a3b/mtp-rt" || true)
      return 0
    }

    if have_assets && [ -f "$cfg" ]; then
      echo "[strata-prep] assets/config already present, skipping" >&2
      exit 0
    fi

    if ! have_assets; then
      echo "[strata-prep] first-run prep: running automated strata launch to download/prepare engine+assets..." >&2
      ${strata} launch \
        --family qwen4-35b-a3b \
        --model UD-Q4_K_XL \
        --model-path ${strata-qwen4-35b-a3b} \
        --data-dir "$data" \
        --context 128k \
        --vision off \
        --tune skip \
        --drafting off \
        --thinking on \
        --effort high \
        --access local \
        --port "''${STRATA_PREP_PORT:-18080}" \
        --no-api-key \
        --yes \
        --no-tui >"$cfg_dir/strata-prep-launch.log" 2>&1 &
      launch_pid=$!

      # launch may serve in foreground (blocking) even with --no-tui; wait for required assets, then stop it.
      i=0
      while [ "$i" -lt 900 ]; do
        if have_assets; then
          break
        fi
        if ! kill -0 "$launch_pid" 2>/dev/null; then
          break
        fi
        i=$((i + 1))
        sleep 2
      done
      ${strata} launch --stop >/dev/null 2>&1 || true
      kill "$launch_pid" >/dev/null 2>&1 || true
      wait "$launch_pid" 2>/dev/null || true

      if ! have_assets; then
        echo "[strata-prep] missing required prepared assets after automated launch under $data" >&2
        echo "[strata-prep] expected at least: $tokenizer and trunk40.gguf + expert-profile-40x256.bin under $data/models/qwen4-35b-a3b" >&2
        echo "[strata-prep] first-run prep needs network + writable STRATA_DATA_DIR/STRATA_COMPONENTS_DIR + GPU access." >&2
        echo "[strata-prep] see log: $cfg_dir/strata-prep-launch.log" >&2
        exit 1
      fi
    else
      echo "[strata-prep] prepared assets found, generating missing config..." >&2
    fi

    mtp_json=""
    if [ -n "$mtp" ]; then
      mtp_json=",
      \"qwen4_mtp\": \"$mtp\",
      \"qwen4_mtp_mode\": \"auto\",
      \"qwen4_mtp_spec\": 3"
    fi

    cat > "$cfg" <<JSON
    {
      "exe": "component:strata-q4-lite",
      "args": [
        "--pack", "$pack_dir",
        "--native", "$native",
        "--native-dense-gguf", "$native",
        "--ple-gguf", "${strata-qwen4-35b-a3b-shard2}",
        "--expert-profile", "$profile",
        "--expert-cache", "auto",
        "--prefill", "4096",
        "--vram-reserve-mib", "512",
        "--kv", "int8",
        "--spec", "2",
        "--max-context", "131072",
        "--kv-resident", "32768"
      ],
      "tokenizer": "$tokenizer",
      "model_name": "qwen4-35b-a3b-ud-q4_k_xl",
      "arch": "qwen4exp_q4_lite",
      "log": "$cfg_dir/strata-qwen4-35b-a3b.engine.log",
      "lib_dirs": [],
      "port": 8080,
      "drafting": "off",
      "effort": "high",
      "thinking": "on",
      "ui_thinking_written": "on",
      "backend": "hip"$mtp_json,
      "shape_title": "Qwen Qwen4-35B-A3B",
      "host": "127.0.0.1",
      "open_browser": false,
      "ui_effort_base": { "effort": "high", "thinking": "on", "ui_thinking_written": "on" }
    }
    JSON
    echo "[strata-prep] config ready: $cfg" >&2
  '';

  strata-qwen4-35b-a3b-serve = pkgs.writeShellScript "llama-swap-strata-qwen4-35b-a3b" ''
    set -eu
    ${strata-qwen4-35b-a3b-env}
    # llama-swap passes PORT via env and may also include it in cmd; accept either.
    port="''${PORT:-8080}"
    while [ $# -gt 0 ]; do
      case "$1" in
        --port) port="$2"; shift 2 ;;
        --port=*) port="''${1#--port=}"; shift ;;
        *) shift ;;
      esac
    done
    if [ ! -f "$cfg" ]; then
      echo "[strata-llama-swap] missing generated config: $cfg (strata-qwen4-35b-a3b-prep.service must run first)" >&2
      exit 1
    fi
    exec ${strata} serve --config "$cfg" --host 127.0.0.1 --port "$port"
  '';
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
          healthCheckTimeout = 120;
          startPort = 10001; # Ports automatically increment from here for ${PORT}

          models =
            let
              cleaner = pkgs.fetchurl {
                url = "https://huggingface.co/unsloth/Qwen3.5-9B-MTP-GGUF/resolve/main/Qwen3.5-9B-UD-Q4_K_XL.gguf?download=true";
                hash = "sha256-Ni+FotfbwCWekm1awzyg0PF/03U0ltZb/SEGOEySnT8=";
              };
              whisper = pkgs.fetchurl {
                url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3.bin";
                hash = "sha256-ZNGCtEC5jVIDxPm9VBVE2ExgUZbE97hF36EfsjWU0eI=";
              };
            in
            {
              # Strata server (OpenAI-compatible), configured from the working /tmp/strata(_state) launch config.
              # Prep is done by strata-qwen4-35b-a3b-prep.service; this command only serves the generated config.
              # NOTE: Strata still downloads/manages its engine at runtime (not Nix-pinned).
              # NOTE: Requires prepared assets under $STRATA_DATA_DIR (pack/tokenizer/trunk40.gguf/expert-profile/mtp-rt).
              # The PLE GGUF is Nix-downloaded.
              "general" = {
                # ${PORT} must appear in cmd for llama-swap config validation.
                cmd = "${strata-qwen4-35b-a3b-serve} --port \${PORT}";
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

    # Dedicated user so prep and llama-swap can share StateDirectory/CacheDirectory.
    # (llama-swap upstream defaults to DynamicUser, which would isolate services/users.)
    users.users.llama-swap = {
      isSystemUser = true;
      group = "llama-swap";
      home = "/var/lib/llama-swap";
      # GPU access may be needed for Strata/ROCm; adjust groups for your host if required.
      extraGroups = [ "video" "render" ];
    };
    users.groups.llama-swap = { };

    # One-shot prep: downloads/prepares Strata engine+assets and writes the generated serve config.
    # llama-swap starts only after this succeeds, so we don't need a huge healthCheckTimeout.
    systemd.services.strata-qwen4-35b-a3b-prep = {
      description = "Prepare Strata Qwen4-35B-A3B assets/config for llama-swap";
      wantedBy = [ "multi-user.target" ];
      before = [ "llama-swap.service" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      environment = {
        HOME = "/var/lib/llama-swap";
        XDG_DATA_HOME = "/var/lib/llama-swap/.local/share";
        XDG_CACHE_HOME = "/var/cache/llama-swap";
        XDG_CONFIG_HOME = "/var/lib/llama-swap/.config";
        XDG_STATE_HOME = "/var/lib/llama-swap/.local/state";
        STRATA_DATA_DIR = "/var/lib/llama-swap/strata-data";
        STRATA_COMPONENTS_DIR = "/var/lib/llama-swap/strata-components";
        STRATA_CONFIG_DIR = "/var/lib/llama-swap/strata-generated";
      };
      serviceConfig = {
        Type = "oneshot";
        ExecStart = strata-qwen4-35b-a3b-prep;
        # Strata first-run prep may download engine/assets and do GPU work.
        TimeoutStartSec = "infinity";
        RemainAfterExit = true;
        User = "llama-swap";
        Group = "llama-swap";
        DynamicUser = pkgs.lib.mkForce false;
        StateDirectory = "llama-swap";
        CacheDirectory = "llama-swap";
        WorkingDirectory = "/var/lib/llama-swap";
        PrivateDevices = false;
      };
    };

    systemd.services.llama-swap = {
      requires = [ "strata-qwen4-35b-a3b-prep.service" ];
      after = [ "strata-qwen4-35b-a3b-prep.service" ];
      environment = {
        STRATA_DATA_DIR = "/var/lib/llama-swap/strata-data";
        STRATA_COMPONENTS_DIR = "/var/lib/llama-swap/strata-components";
        STRATA_CONFIG_DIR = "/var/lib/llama-swap/strata-generated";
        XDG_CACHE_HOME = "/var/cache/llama-swap";
        XDG_CONFIG_HOME = "/var/lib/llama-swap/.config";
        XDG_STATE_HOME = "/var/lib/llama-swap/.local/state";
        HOME = "/var/lib/llama-swap";
      };
      serviceConfig = {
        ProcSubset = pkgs.lib.mkForce "all";
        DynamicUser = pkgs.lib.mkForce false;
        User = "llama-swap";
        Group = "llama-swap";
        StateDirectory = "llama-swap";
        CacheDirectory = "llama-swap";
        WorkingDirectory = pkgs.lib.mkForce "/var/lib/llama-swap";

        # Strata is wrapped in an FHS (bubblewrap) and runs ROCm/downloaded engine binaries.
        # Upstream llama-swap hardening breaks bwrap/userns/JIT/ROCm.
        RestrictNamespaces = pkgs.lib.mkForce false;
        PrivateUsers = pkgs.lib.mkForce false;
        PrivateMounts = pkgs.lib.mkForce false;
        NoNewPrivileges = pkgs.lib.mkForce false;
        MemoryDenyWriteExecute = pkgs.lib.mkForce false;
        SystemCallFilter = pkgs.lib.mkForce [ ];
        SystemCallArchitectures = pkgs.lib.mkForce "native";
        CapabilityBoundingSet = pkgs.lib.mkForce "~";
        RestrictAddressFamilies = pkgs.lib.mkForce [ "AF_INET" "AF_INET6" "AF_UNIX" "AF_NETLINK" ];
        ProtectSystem = pkgs.lib.mkForce "full";
        ProtectHome = pkgs.lib.mkForce false;
        PrivateTmp = pkgs.lib.mkForce false;
        ProtectProc = pkgs.lib.mkForce "default";
        LockPersonality = pkgs.lib.mkForce false;
        RestrictSUIDSGID = pkgs.lib.mkForce false;
        RemoveIPC = pkgs.lib.mkForce false;
      };
    };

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
