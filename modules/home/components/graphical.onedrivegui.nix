{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.home.graphical.onedrivegui;

  applySettings = pkgs.writeShellApplication {
    name = "onedrivegui-apply-settings";
    runtimeInputs = with pkgs; [
      gnugrep
      gnused
    ];
    text = ''
      set_key() {
        [ -f "$1" ] || return 0
        if grep -q "^$2 *=" "$1"; then
          sed -i "s|^$2 *=.*|$2 = $3|" "$1"
        else
          printf '%s = %s\n' "$2" "$3" >> "$1"
        fi
      }

      for conf in "${config.xdg.configHome}"/onedrive/accounts/*/config; do
        set_key "$conf" monitor_interval '"1800"'
      done
      set_key "${config.xdg.configHome}/onedrive-gui/gui_settings" debug_level INFO
      set_key "${config.xdg.configHome}/onedrive-gui/gui_settings" show_debug False
    '';
  };
in
{
  options.modules.home.graphical.onedrivegui = {
    enable = lib.mkEnableOption "onedrive client and OneDriveGUI, with an autostart memory cap and OOM restart";

    memoryMax = lib.mkOption {
      type = lib.types.str;
      default = "4G";
      description = "MemoryMax for the OneDriveGUI autostart unit; hitting it OOM-kills and restarts the unit.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [
      pkgs.onedrive
      pkgs.onedrivegui
    ];

    # OneDriveGUI writes this file itself with the absolute store path of the build that was
    # running, and never refreshes it while it exists, so autostart kept launching a stale GUI
    # (and the stale onedrive client baked into its PATH) across switches. Own it here so every
    # generation points at the current build; the GUI sees it present and leaves it alone.
    xdg.configFile."autostart/OneDriveGUI.desktop" = {
      force = true;
      text = ''
        [Desktop Entry]
        Type=Application
        Version=1.0
        Name=OneDriveGUI
        Comment=A simple GUI for OneDrive Linux client
        Exec=${lib.getExe pkgs.onedrivegui}
        Icon=OneDriveGUI
        Terminal=false
        Categories=Network;Office;
        StartupNotify=false
        Hidden=false
      '';
    };

    # Drop-in for the unit systemd-xdg-autostart-generator creates from OneDriveGUI.desktop.
    # The onedrive client can balloon to ~16G after suspend/resume with a broken network.
    xdg.configFile."systemd/user/app-OneDriveGUI@autostart.service.d/memory-cap.conf" = {
      force = true;
      text = lib.generators.toINI { } {
        Unit = {
          StartLimitIntervalSec = "1h";
          StartLimitBurst = 5;
        };
        Service = {
          # The GUI rewrites its settings on exit, so apply ours right before it starts.
          ExecStartPre = "-${lib.getExe applySettings}";
          MemoryMax = cfg.memoryMax;
          OOMPolicy = "stop";
          Restart = "on-failure";
          RestartSec = "30s";
        };
      };
    };
  };
}
