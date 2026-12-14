{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.home.graphical.onedrivegui;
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
          MemoryMax = cfg.memoryMax;
          OOMPolicy = "stop";
          Restart = "on-failure";
          RestartSec = "30s";
        };
      };
    };
  };
}
