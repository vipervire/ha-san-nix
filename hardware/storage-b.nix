{ ... }:

{
  # Replace this stub with the real output of:
  #   nixos-generate-config --show-hardware-config > hardware/storage-b.nix
  #
  # The flake is intentionally self-contained so it evaluates out of the box,
  # but these root/boot settings are placeholders and must be replaced.

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  boot.initrd.availableKernelModules = [ "ahci" "nvme" "sd_mod" "xhci_pci" "usbhid" ];

  fileSystems."/" = {
    device = "/dev/disk/by-label/NIXOS_ROOT";
    fsType = "ext4";
  };

  swapDevices = [ ];
}
