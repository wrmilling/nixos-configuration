# This file defines overlays
{ inputs, ... }:
{
  # This one brings our custom packages from the 'pkgs' directory
  additions = final: _prev: import ../pkgs { pkgs = final; };

  # This one contains whatever you want to overlay
  # You can change versions, add patches, set compilation flags, anything really.
  # https://nixos.wiki/wiki/Overlays

  # Provides pkgs.claude-code from the sadjow/claude-code-nix flake.
  # Kept as a separate overlay so it can be selectively applied to home
  # configurations without touching NixOS hosts.
  claude-code = inputs.claude-code-nix.overlays.default;

  # Provides pkgs.fast-resume from the angristan/fast-resume flake's own
  # package output (no overlays output upstream, unlike claude-code-nix).
  fast-resume = final: _prev: {
    fast-resume = inputs.fast-resume.packages.${final.stdenv.hostPlatform.system}.default;
  };

  claude-desktop = final: _prev: {
    claude-desktop =
      (import inputs.nixpkgs-claude-desktop {
        system = final.stdenv.hostPlatform.system;
        config.allowUnfree = true;
      }).claude-desktop;
  };

  modifications = final: prev: {
    # Drop once the nixpkgs pname matches the dist metadata (onedrive-gui)
    onedrivegui = prev.onedrivegui.overridePythonAttrs { pname = "onedrive-gui"; };
    # Drop once nixpkgs includes https://github.com/NixOS/nixpkgs/pull/607930
    uefi-firmware-parser = final.python3Packages.toPythonApplication final.python3Packages.uefi-firmware;
    # Drop once nixpkgs includes https://github.com/NixOS/nixpkgs/pull/607502
    prusa-slicer = prev.prusa-slicer.overrideAttrs (old: {
      patches = old.patches ++ [
        (final.fetchurl {
          url = "https://raw.githubusercontent.com/NixOS/nixpkgs/0e9c4f5f1d61de3900a7fc1ff9ac738ee1ad79d0/pkgs/by-name/pr/prusa-slicer/fix-clang-warnings.patch";
          hash = "sha256-VUFsA62U/AjKBAIBfnBmo6BP/r8pmilsWBr/JYmQDjQ=";
        })
      ];
    });
  };

  # When applied, the stable nixpkgs set (declared in the flake inputs) will
  # be accessible through 'pkgs.stable'
  stable-packages = final: _prev: {
    stable = import inputs.nixpkgs-stable {
      system = final.stdenv.hostPlatform.system;
      config.allowUnfree = true;
    };
  };

  # When applied, the unstable-small nixpkgs set (declared in the flake inputs)
  # will be accessible through 'pkgs.unstable-small'
  unstable-small-packages = final: _prev: {
    unstable-small = import inputs.nixpkgs-unstable-small {
      system = final.stdenv.hostPlatform.system;
      config.allowUnfree = true;
    };
  };
}
