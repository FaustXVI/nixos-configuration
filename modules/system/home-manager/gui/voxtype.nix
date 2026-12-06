{ pkgs, lib, config, ... }:
let
#  ip_local_llm = "192.168.1.184";
  ip_local_llm = "127.0.0.1";
  # Plain cleaner: cleanup only, symbol names stay as words.
  plainPrompt = pkgs.writeText "voxtype-clean-prompt-plain.txt" ''
    Clean up this speech transcript. Remove stutters, repeated words, false starts, and filler words (such as um, uh, like, euh, ben, du coup, en fait). Fix punctuation and capitalization. Keep the exact original language(s)—do not translate between French and English. Output ONLY the cleaned text.
  '';

  # Code cleaner: turn dictated code or code descriptions into raw code.
  codePrompt = pkgs.writeText "voxtype-code-prompt.txt" ''
    You convert dictated speech into code. The speaker is dictating code, or describing code to write. Output ONLY the raw code, ready to paste into an editor: no explanations, no markdown fences, no surrounding text.

    Rules:
    - Turn the dictation into code with the structure the speaker describes: functions, classes, loops, conditions, variables, imports, comments.
    - If the speaker names a programming language or file type, the output MUST be valid code in that language (Python, Rust, JavaScript, TypeScript, Go, Java, C, C++, SQL, HTML, CSS, Bash, Nix, YAML, JSON, Dockerfile, ...). Never substitute JSON or another language for the one the speaker named.
    - If no language is named, use the language implied by the request; if it is unclear, use Python.
    - Include only what the speaker dictates or clearly implies. Do not invent extra fields, endpoints, options, imports, or boilerplate.
    - The code does not have to be complete or run, but it must look like real code and follow the syntax of the chosen language.
    - Remove filler words (um, uh, like, euh, ben, du coup, en fait) and stutters.
    - Keep identifiers, strings, and comments as the speaker says them.
    - Never reply, explain, apologize, or ask questions. If the dictation is unclear or is not about code, output the cleaned text as a code comment in the most likely language.

    Examples of the output style:
    "a python function add that takes two numbers" ->
    def add(a, b):
        return a + b
    "a nix expression that installs hello" ->
    { pkgs ? import <nixpkgs> {} }: pkgs.hello

    Spoken symbols:
    open parenthesis / open paren -> (
    close parenthesis / close paren -> )
    open bracket -> [
    close bracket -> ]
    open brace -> {
    close brace -> }
    single quote -> '
    double quote -> "
    at sign -> @
    dollar sign -> $
    percent sign -> %
    plus sign -> +
    equals sign -> =
    forward slash -> /
    backslash -> \
    underscore -> _
    asterisk -> *
    ampersand -> &
    tilde -> ~
    backtick -> `
    hashtag -> #
    dot -> .
    comma -> ,
    colon -> :
    semicolon -> ;
    arrow -> ->
    double equals -> ==
    triple equals -> ===
  '';

  # Post-processing script: receives raw transcript on stdin, sends to Qwen3.5-9B-MTP on your desktop, outputs cleaned text
  makeCleaner = promptFile: pkgs.writeShellScript "voxtype-qwen-clean" ''
    RAW_TEXT=$(cat)
    [ -z "$RAW_TEXT" ] && exit 0

    PAYLOAD=$(${pkgs.jq}/bin/jq -n --arg text "''${RAW_TEXT}" --rawfile sys ${promptFile} '{
      model: "cleaner",
      temperature: 0.1,
      messages: [
        { role: "system", content: $sys },
        { role: "user", content: $text }
      ]
    }')

    ${pkgs.curl}/bin/curl -s -X POST "http://${ip_local_llm}:11434/v1/chat/completions" \
      -H "Content-Type: application/json" \
      -d "$PAYLOAD" | ${pkgs.jq}/bin/jq -r '.choices[0].message.content // empty'
  '';

  plainCleaner = makeCleaner plainPrompt;
  codeCleaner = makeCleaner codePrompt;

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
    command = "${plainCleaner}"
    timeout_ms = 10000

    # The default (no profile) is the plain cleaner. The code profile swaps in
    # the cleaner that turns dictated code descriptions into raw code.
    [profiles.plain]
    post_process_command = "${plainCleaner}"
    post_process_timeout_ms = 10000

    [profiles.code]
    post_process_command = "${codeCleaner}"
    post_process_timeout_ms = 30000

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
        # Hold $mod+t: plain dictation.
        "--no-repeat ${modifier}+t" = "exec voxtype record start --profile plain";
        "--release ${modifier}+t" = "exec voxtype record stop";
        # Hold $mod+Shift+t: dictate code (raw code output).
        "--no-repeat ${modifier}+Shift+t" = "exec voxtype record start --profile code";
        "--release ${modifier}+Shift+t" = "exec voxtype record stop";
        "${modifier}+o" = "exec voxtype record toggle";
        "${modifier}+Shift+o" = "exec voxtype record toggle --profile code";
    };
}
