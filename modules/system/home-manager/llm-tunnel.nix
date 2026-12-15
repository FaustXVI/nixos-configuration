{ config, pkgs, lib, ... }:
let
  cfg = config.xadetComputer.llmTunnel;
  ssh = lib.getExe pkgs.openssh;

  # Manual, hardware-key-only tunnel (Option B). No secret on disk, no systemd
  # service: the YubiKey key lives in gpg-agent (programs.gnupg.agent with
  # enableSSHSupport), whose pinentry is a GUI popup, so even this detached
  # process can prompt for the PIN on the first connection. The agent then
  # caches the key, so reconnects in the loop need no further interaction.
  tunnelScript = pkgs.writeShellScriptBin "llm-tunnel" ''
    set -u

    STATE_DIR="''${XDG_STATE_HOME:-$HOME/.local/state}/llm-tunnel"
    LOG_FILE="$STATE_DIR/llm-tunnel.log"
    PID_FILE="$STATE_DIR/pid"
    DESKTOP_IP="${cfg.desktopLanIp}"
    SSH="${ssh}"

    log() { printf '%s %s\n' "$(date -Is)" "$*"; }

    # No-auth TCP reachability probe: never prompts for the YubiKey PIN, so
    # target selection works before the key is loaded into the agent.
    tcp_up() {
      timeout 3 bash -c "exec 3<>/dev/tcp/$1/$2" 2>/dev/null
    }

    # Prefer a direct LAN connection; fall back to the NAS jump when the
    # desktop is not directly reachable (e.g. while traveling). Re-probed on
    # every (re)connect, so it converges to direct LAN once the desktop boots.
    pick_target() {
      if tcp_up "$DESKTOP_IP" 22; then
        echo "desktop-home-lan"
      else
        echo "desktop-home-jump"
      fi
    }

    run_loop() {
      while true; do
        target="$(pick_target)"
        log "connecting via $target"
        "$SSH" -N \
          -o ExitOnForwardFailure=yes \
          -o ServerAliveInterval=15 \
          -o ServerAliveCountMax=3 \
          -L 11434:127.0.0.1:11434 \
          -L 1337:127.0.0.1:1337 \
          "$target" &
        ssh_pid=$!
        wait "$ssh_pid"
        ssh_pid=""
        log "tunnel via $target dropped; retrying in 5s"
        sleep 5 &
        wait $!
      done
    }

    is_running() {
      [ -f "$PID_FILE" ] && kill -0 "$(cat "$PID_FILE")" 2>/dev/null
    }

    mkdir -p "$STATE_DIR"

    case "''${1:-start}" in
      start)
        if is_running; then
          echo "llm-tunnel already running (pid $(cat "$PID_FILE"))"
          exit 0
        fi
        # Detach into a new session (survives terminal close) so the daemon
        # is not tied to this shell.
        setsid "$0" __daemon >>"$LOG_FILE" 2>&1 </dev/null &
        for i in 1 2 3 4 5 6 7 8 9 10; do
          [ -s "$PID_FILE" ] && break
          sleep 0.1
        done
        if is_running; then
          echo "llm-tunnel started (pid $(cat "$PID_FILE")); logs: $LOG_FILE"
        else
          echo "llm-tunnel failed to start; see $LOG_FILE"
          exit 1
        fi
        ;;
      __daemon)
        echo $$ >"$PID_FILE"
        ssh_pid=""
        # On stop, kill the ssh child and remove the pidfile, then exit.
        cleanup() {
          trap - TERM INT EXIT
          [ -n "$ssh_pid" ] && kill "$ssh_pid" 2>/dev/null
          rm -f "$PID_FILE"
          exit 0
        }
        trap cleanup TERM INT
        trap 'rm -f "$PID_FILE"' EXIT
        run_loop
        ;;
      stop)
        if is_running; then
          pid="$(cat "$PID_FILE")"
          kill -TERM "$pid" 2>/dev/null || true
          for i in 1 2 3 4 5 6 7 8 9 10; do
            kill -0 "$pid" 2>/dev/null || break
            sleep 0.1
          done
          kill -KILL "$pid" 2>/dev/null || true
          rm -f "$PID_FILE"
          echo "llm-tunnel stopped"
        else
          echo "llm-tunnel not running"
          rm -f "$PID_FILE" 2>/dev/null || true
        fi
        ;;
      status)
        if is_running; then
          echo "running (pid $(cat "$PID_FILE"))"
        else
          echo "not running"
        fi
        ;;
      logs)
        if [ -f "$LOG_FILE" ]; then
          tail -n "''${2:-50}" "$LOG_FILE"
        else
          echo "no logs yet ($LOG_FILE)"
        fi
        ;;
      restart)
        "$0" stop || true
        "$0" start
        ;;
      *)
        echo "usage: llm-tunnel [start|stop|restart|status|logs [N]]"
        exit 1
        ;;
    esac
  '';
in
lib.mkIf cfg.enable {
  home.packages = [ tunnelScript ];
}