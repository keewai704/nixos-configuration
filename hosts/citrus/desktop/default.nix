{
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./airplay.nix
    ./audio.nix
    ./discord
    ./gaming
    ./input-method
    ./material-3-expressive
    ./onepassword.nix
    ./pi-theme
    ./shojiwm
    ./sunshine
    ./theme.nix
    ./zen-browser
  ];

  _module.args.updateJson = lib.getExe (
    pkgs.writeShellApplication {
      name = "update-json";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.jq
      ];
      text = ''
        file=$1
        shift
        merged=$(mktemp "$file.XXXXXX")
        trap 'rm -f "$merged"' EXIT
        jq "$@" "$file" >"$merged"
        mv "$merged" "$file"
      '';
    }
  );

  hardware.i2c.enable = true;
  users.users.keewai.extraGroups = [ "i2c" ];

  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  services.gnome.gnome-keyring.enable = true;
  security.pam.services.sddm.enableGnomeKeyring = true;

  programs.thunar.enable = true;
  programs.xfconf.enable = true;
  services.gvfs.enable = true;
  services.tumbler.enable = true;
  xdg.mime.defaultApplications."inode/directory" = "thunar.desktop";

  home-manager.users.keewai = {
    programs.kitty.enable = true;

    home.packages = [
      pkgs.bitwarden-desktop
      pkgs.ddcutil
      pkgs.jq
      pkgs.wl-clipboard
    ];
  };
}
