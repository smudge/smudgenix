# NVIDIA GPUs: defaults for a Wayland (niri) desktop, on hosts that turn on
# NVIDIA's driver (`"nvidia"` in services.xserver.videoDrivers, as
# nixos-hardware's common-gpu-nvidia* modules set). Other hosts get none of
# it. Each setting is only a default.
{ config, lib, ... }:

let
  nv = config.hardware.nvidia;
  prime = nv.prime.offload.enable || nv.prime.sync.enable || nv.prime.reverseSync.enable;
in
lib.mkIf nv.enabled {
  hardware.nvidia = {
    # The open kernel modules, which NVIDIA recommends for every GPU they
    # support (Turing, GTX 16xx / RTX 20xx, on). Drivers from 590 on support
    # nothing older, so hosts on an older branch (e.g. legacy_580, for
    # Maxwell to Volta) keep the proprietary ones. With the open modules,
    # the kernel tells the driver about suspend (kernelSuspendNotifier).
    open = lib.mkDefault (lib.versionAtLeast nv.package.version "590");
    # Save video memory across suspend and hibernate, so the desktop and
    # apps come back intact.
    powerManagement.enable = lib.mkDefault true;
    # nvidia-settings is mostly for X11 sessions.
    nvidiaSettings = lib.mkDefault false;
  };

  # The driver keeps freed video memory around for reuse, except in the
  # compositors its own profiles list, which niri isn't one of; otherwise
  # niri holds on to hundreds of MB more than it uses.
  environment.etc."nvidia/nvidia-application-profiles-rc.d/50-niri.json" =
    lib.mkIf config.smudgenix.desktop.niri.enable {
      text = builtins.toJSON {
        rules = [{ pattern = { feature = "procname"; matches = "niri"; }; profile = "smudgenix-niri"; }];
        profiles = [{ name = "smudgenix-niri"; settings = [{ key = "GLVidHeapReuseRatio"; value = 0; }]; }];
      };
    };

  # Video decoding (VA-API) through nvidia-vaapi-driver, which libva only
  # picks when asked. Hybrid (PRIME) laptops decode on the integrated GPU.
  environment.sessionVariables = lib.mkIf (nv.videoAcceleration && !prime) {
    LIBVA_DRIVER_NAME = "nvidia";
  };
}
