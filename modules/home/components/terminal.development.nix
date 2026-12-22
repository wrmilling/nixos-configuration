{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.home.terminal.development;

  # Prefer Node.js 22 if available, fall back otherwise
  node = if pkgs ? nodejs_22 then pkgs.nodejs_22 else (pkgs.nodejs_latest or pkgs.nodejs);
in
{
  options.modules.home.terminal.development = {
    enable = lib.mkEnableOption "development configuration file settings";
  };

  config = lib.mkIf cfg.enable {
    # Packages
    home.packages = [
      node
      pkgs.gh
      pkgs.python3
      pkgs.python314Packages.pip
    ];
  };
}
