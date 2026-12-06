{ pkgs, lib, config, ... }:
let
#  ip_local_llm = "192.168.1.184";
  ip_local_llm = "127.0.0.1";
  # Post-processing script: receives raw transcript on stdin, sends to Qwen3.5-9B-MTP on your desktop, outputs cleaned text
  qwenCleaner = pkgs.writeShellScript "voxtype-qwen-clean" ''
    RAW_TEXT=$(cat)
    [ -z "$RAW_TEXT" ] && exit 0

    PAYLOAD=$(${pkgs.jq}/bin/jq -n --arg text "''${RAW_TEXT}" '{
      model: "cleaner",
      temperature: 0.1,
      messages: [
        {
          role: "system",
          content: "Clean up this speech transcript. Remove stutters, repeated words, false starts, and filler words (such as um, uh, like, euh, ben, du coup, en fait). Fix punctuation and capitalization. Keep the exact original language(s)—do not translate between French and English. Output ONLY the cleaned text."
        },
        { role: "user", content: $text }
      ]
    }')

    ${pkgs.curl}/bin/curl -s -X POST "http://${ip_local_llm}:11434/v1/chat/completions" \
      -H "Content-Type: application/json" \
      -d "$PAYLOAD" | ${pkgs.jq}/bin/jq -r '.choices[0].message.content // empty'
  '';

  voxtypeConfig = pkgs.writeText "voxtype-config.toml" ''
    # Write current state to $XDG_RUNTIME_DIR/voxtype/state for Waybar
    state_file = "auto"

    [hotkey]
    enabled = false # Let Sway handle the hotkey natively

    [whisper]
    mode = "remote"
    remote_endpoint = "http://${ip_local_llm}:11434"
    remote_model = "whisper"
    language = "auto"

    [output]
    mode = "type"

    [output.post_process]
    command = "${qwenCleaner}"
    timeout_ms = 10000

    [osd]
    enabled = false

    # Icons used by the Waybar module (mic / record dot / spinner / mic-off)
    [status]
    icon_theme = "nerd-font"

    # Sound cues on record start, stop, and transcription complete
    [audio.feedback]
    enabled = true
    theme = "default"
    volume = 0.6
  '';
in {
    home.packages = [
    pkgs.voxtype
    ];
      # 1. Run Voxtype background daemon
  systemd.user.services.voxtype = {
    Unit = {
      Description = "Voxtype push-to-talk daemon";
      After = [ "graphical-session.target" "pipewire.service" ];
      PartOf = [ "graphical-session.target" ];
      # Restart the daemon when config.toml changes (it is only read at startup)
      X-Restart-Triggers = [ voxtypeConfig ];
    };
    Service = {
      ExecStart = "${pkgs.voxtype}/bin/voxtype daemon";
      Restart = "on-failure";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # 2. Voxtype configuration (~/.config/voxtype/config.toml)
  xdg.configFile."voxtype/config.toml".source = voxtypeConfig;
  wayland.windowManager.sway.config.keybindings =
    let
      modifier = config.home-manager.users.xadet.wayland.windowManager.sway.config.modifier;
    in
    pkgs.lib.mkOptionDefault {
        "--no-repeat ${modifier}+t" = "exec voxtype record start";
        "--release ${modifier}+t" = "exec voxtype record stop";
        "${modifier}+o" = "exec voxtype record toggle";
    };
}
