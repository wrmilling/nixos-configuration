{
  config,
  lib,
  options,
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

  config = lib.mkIf cfg.enable (
    lib.optionalAttrs (options ? hardware.uinput) {
      environment.systemPackages = [ pkgs.handy ];

      # Handy types through dotool, which needs /dev/uinput (wtype is unsupported on KWin);
      # modules/nixos/users/w4cbe.nix joins the uinput group when it exists.
      hardware.uinput.enable = true;
    }
    // lib.optionalAttrs (options ? homebrew) {
      # The signed cask keeps macOS microphone/accessibility grants across updates; a nix store app loses them.
      homebrew.casks = [ "handy" ];
    }
  );
}
