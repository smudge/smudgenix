{ pkgs, lib, ... }:

{
  # Use latest Linux kernel (a host can pin another, e.g. one its
  # out-of-tree drivers support):
  boot.kernelPackages = lib.mkDefault pkgs.linuxPackages_latest;

  # Allow unfree packages and firmware (e.g. GPU, wifi & bluetooth blobs):
  nixpkgs.config.allowUnfree = true;
  hardware.enableRedistributableFirmware = lib.mkDefault true;

  # Compressed swap in RAM, so memory pressure (a big build, a runaway app)
  # slows things down before the OOM killer steps in. Hosts can turn it off.
  zramSwap.enable = lib.mkDefault true;

  # Support flakes, and go flake-only (no channels; <nixpkgs> resolves to
  # the system's flake nixpkgs):
  nix = {
    extraOptions = ''
      experimental-features = nix-command flakes
    '';
    channel.enable = false;
  };

  # Disable the NixOS documentation app.
  documentation.nixos.enable = false;

  # Install git and use libsecret.
  programs.git = {
    enable = true;
    package = pkgs.gitFull;
    config.credential.helper = "libsecret";
  };

  # Install neovim by default, and alias vi/vim.
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    viAlias = true;
    vimAlias = true;
  };
}
