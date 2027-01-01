{
  inputs,
  lib,
  pkgs,
  updateJson,
  ...
}:
let
  package = inputs.shoji-bar-4.packages.${pkgs.stdenv.hostPlatform.system}.default;

  wallpaper = ../wallpaper.png;

  settings = builtins.toJSON {
    mode = "dark";
    seed_from_wallpaper = true;
    pinned = [
      "zen-beta"
      "kitty"
      "thunar"
      "discord"
      "steam"
    ];
  };
in
{
  hardware.bluetooth.enable = true;
  services.upower.enable = true;
  services.power-profiles-daemon.enable = true;

  home-manager.users.keewai = {
    home.packages = [
      package
      pkgs.zenity
    ];

    home.activation.shojiBarSettings = inputs.home-manager.lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      wallpapers="$HOME/Pictures/wallpapers"
      settings="''${XDG_STATE_HOME:-$HOME/.local/state}/shoji-bar-4/settings.json"
      run mkdir -p "$wallpapers" "$(dirname "$settings")"
      run install -m644 ${wallpaper} "$wallpapers/citrus.png"
      if [ ! -s "$settings" ]; then
        echo ${lib.escapeShellArg settings} > "$settings"
        run ${updateJson} "$settings" --arg wallpaper "$wallpapers/citrus.png" '.wallpaper = $wallpaper'
      fi
    '';
  };
}
