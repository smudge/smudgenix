{ config, lib, ... }:

let
  cfg = config.smudgenix;
in
{
  options.smudgenix.windowsCompat = lib.mkEnableOption
    "dual-booting with Windows (os-prober, NTFS, local-time hardware clock, and GRUB remembering the last-booted entry)";

  config = {
    # Prefer GRUB:
    boot.loader = {
      systemd-boot.enable = false;
      efi.canTouchEfiVariables = true;
      grub = {
        enable = true;
        device = "nodev";
        efiSupport = true;
        useOSProber = cfg.windowsCompat;
        # Boot whatever booted last, so a restart (e.g. for Windows updates)
        # comes back to the same OS. (os-prober's entries save it too.)
        default = lib.mkIf cfg.windowsCompat (lib.mkDefault "saved");
        extraEntries = ''
          menuentry "Reboot" {
            reboot
          }
          menuentry "Poweroff" {
            halt
          }
        '';
      };
    };

    # Show boot spinner:
    boot.kernelParams = [ "quiet" ];
    boot.plymouth.enable = true;

    boot.supportedFilesystems = lib.mkIf cfg.windowsCompat [ "ntfs" ];
    time.hardwareClockInLocalTime = cfg.windowsCompat;
  };
}
