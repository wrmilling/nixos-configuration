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

    memoryHigh = lib.mkOption {
      type = lib.types.str;
      default = "3G";
      description = "MemoryHigh for the OneDriveGUI autostart unit (GUI + onedrive client).";
    };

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
          MemoryHigh = cfg.memoryHigh;
          MemoryMax = cfg.memoryMax;
          OOMPolicy = "stop";
          Restart = "on-failure";
          RestartSec = "30s";
        };
      };
    };
  };
}
