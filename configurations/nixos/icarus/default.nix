{
  inputs,
  pkgs,
  secrets,
  ...
}:
{
  imports = [
    inputs.hardware.nixosModules.hp-elitebook-845g8
    inputs.home-manager.nixosModules.home-manager
    inputs.nixpkgs-xr.nixosModules.nixpkgs-xr
    ./hardware.nix
  ];

  modules = {
    machineType.laptop.enable = true;
    nixos.threeDPrinting.enable = true;
    nixos.amateurRadio.enable = true;
    nixos.appimage.enable = true;
    nixos.agentSandbox = {
      enable = true;
      vcpu = 6;
      memoryMB = 12288;
      diskSizeMB = 65536;
      sessionSync.profile = "personal";
      extraShares = [
        {
          # Matches the path modules/home/personal.nix's activation script copies to.
          source = "/home/w4cbe/.config/agent-sandbox/kube";
          mountPoint = "/home/w4cbe/.kube";
          tag = "kube";
          readOnly = true;
        }
        {
          # Matches the path modules/home/personal.nix's activation script copies to.
          source = "/home/w4cbe/.config/agent-sandbox/z-ai";
          mountPoint = "/home/w4cbe/.config/agent-sandbox/z-ai";
          tag = "z-ai";
          readOnly = true;
        }
        {
          # Matches the path modules/home/personal.nix's activation script copies to.
          source = "/home/w4cbe/.config/agent-sandbox/opencode-go";
          mountPoint = "/home/w4cbe/.config/agent-sandbox/opencode-go";
          tag = "opencode-go";
          readOnly = true;
        }
      ];
    };
    nixos.development.enable = true;
    nixos.dictation.enable = true;
    nixos.dockerRootless.enable = true;
    nixos.flipper.enable = true;
    # nixos.fusion360.enable = true;
    nixos.gaming.enable = true;
    # nixos.vr.enable = true;
    nixos.k8sUtils.enable = true;
    nixos.nzbget.enable = true;
    # nixos.ollama.enable = true;
    nixos.printing.enable = true;
    nixos.secureboot.enable = true;
    nixos.smartcard.enable = true;
    nixos.tailscale.enable = true;
    nixos.virtualization.enable = true;
    nixos.visualBoot.enable = true;
    nixos.vpn.enable = true;
    nixos.wireshark.enable = true;
  };

  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Enabled by microvm.nix, but there is nothing to merge with a single VM.
  hardware.ksm.enable = false;

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking = {
    hostName = "icarus";
    domain = secrets.hosts.common.domain;
  };

  system.stateVersion = "25.05";
}
