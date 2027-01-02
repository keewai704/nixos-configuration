{ inputs, lib, ... }:
{
  imports = [
    ./home-manager.nix
    ./memory.nix
    ./network.nix
    ./nix.nix
    ./secrets.nix
    ./users.nix
  ];

  _module.args.fillTemplate =
    file: replacements:
    lib.replaceStrings (lib.attrNames replacements) (lib.attrValues replacements) (
      builtins.readFile file
    );

  nixpkgs = {
    config.allowUnfree = true;
    overlays = [ (import ../../pkgs { inherit inputs; }) ];
  };
  documentation.nixos.enable = false;
  programs.nix-ld.enable = true;

  i18n.defaultLocale = "ja_JP.UTF-8";
  time.timeZone = "Asia/Tokyo";

  services.journald.settings.Journal = {
    SystemMaxUse = "512M";
    RuntimeMaxUse = "128M";
  };
}
