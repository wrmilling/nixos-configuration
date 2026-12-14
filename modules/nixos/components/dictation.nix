{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.nixos.dictation;
in
{
  options.modules.nixos.dictation = {
    enable = lib.mkEnableOption "offline speech-to-text dictation (Handy)";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ pkgs.handy ];

    # Handy types through dotool, which needs /dev/uinput (wtype is unsupported on KWin);
    # modules/nixos/users/w4cbe.nix joins the uinput group when it exists.
    hardware.uinput.enable = true;
  };
}
