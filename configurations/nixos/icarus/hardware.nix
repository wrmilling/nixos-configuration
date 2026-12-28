{
  config,
  lib,
  pkgs,
  modulesPath,
  ...
}:
{
  imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];

  boot.initrd.availableKernelModules = [
    "nvme"
    "xhci_pci"
    "usb_storage"
    "sd_mod"
  ];
  boot.initrd.kernelModules = [ ];
  boot.kernelModules = [
    "kvm-amd"
    "zenpower"
  ]; # Added zenpower
  boot.extraModulePackages = [ config.boot.kernelPackages.zenpower ]; # Added zenpower
  boot.blacklistedKernelModules = [ "k10temp" ]; # Added zenpower

  # Fingerprint Reader
  services.fprintd.enable = true;
  services.fprintd.tod.enable = true;
  services.fprintd.tod.driver = pkgs.libfprint-2-tod1-goodix;

  # Boot greeter uses the "login" PAM service; fprintd there blocks password
  # login for its full timeout when the sensor isn't touched. Screen unlock
  # still gets fingerprint via the separate kde/kde-fingerprint services.
  security.pam.services.login.fprintAuth = false;

  # Goodix reader (06cb:00df) intermittently fails to come back after suspend
  # (device errors out, kernel force-disconnects and re-enumerates it) -
  # breaking fingerprint unlock right after waking. Force a clean
  # re-enumeration on resume instead of waiting for a failed unlock attempt
  # to trigger the kernel's own error recovery.
  powerManagement.resumeCommands = ''
    for dev in /sys/bus/usb/devices/*/idVendor; do
      d=$(dirname "$dev")
      if [ "$(cat "$d/idVendor" 2>/dev/null)" = "06cb" ] && [ "$(cat "$d/idProduct" 2>/dev/null)" = "00df" ]; then
        echo 0 > "$d/authorized"
        sleep 0.3
        echo 1 > "$d/authorized"
      fi
    done
  '';

  # The EC wakes the laptop from s2idle on every 1% battery change. Ignore it when sleeping
  # with the lid open; with it closed, keep it so opening the lid wakes (KDE re-suspends otherwise).
  powerManagement.powerDownCommands = ''
    if grep -q open /proc/acpi/button/lid/*/state; then
      echo Y > /sys/module/acpi/parameters/ec_no_wakeup
    else
      echo N > /sys/module/acpi/parameters/ec_no_wakeup
    fi
  '';

  # linux-firmware 20261224 breaks the QCNFA765 (https://github.com/CachyOS/CachyOS-PKGBUILDS/issues/2369);
  # keep the previous image until a newer one is confirmed working.
  hardware.firmware =
    let
      amss = pkgs.fetchurl {
        url = "https://gitlab.com/kernel-firmware/linux-firmware/-/raw/20261124/ath11k/WCN6855/hw2.0/amss.bin";
        hash = "sha256-4Ssj3cS40tKhCmUaXW/c0A9g/K6ITSz12tF2JyEfzf0=";
      };
    in
    lib.mkBefore [
      (pkgs.runCommand "wcn6855-firmware-20261124" { } ''
        install -Dm444 ${amss} $out/lib/firmware/ath11k/WCN6855/hw2.0/amss.bin
      '')
    ];

  # filesystem.nix enables rpcbind for NFS hosts; icarus has no NFS mounts and doesn't need it exposed.
  services.rpcbind.enable = lib.mkForce false;

  fileSystems."/" = {
    device = "/dev/mapper/cryptroot";
    fsType = "ext4";
  };

  boot.initrd.luks.devices."cryptroot" = {
    device = "/dev/disk/by-uuid/49badd4e-2c54-4ec0-a4f4-893e664df466";
    allowDiscards = true;
    crypttabExtraOpts = [
      "tpm2-device=auto"
      "tpm2-measure-pcr=yes"
    ];
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-uuid/B107-307C";
    fsType = "vfat";
    options = [
      "fmask=0022"
      "dmask=0022"
    ];
  };

  swapDevices = [ ];

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
