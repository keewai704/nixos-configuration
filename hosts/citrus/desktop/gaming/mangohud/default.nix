{
  paletteHook,
  pkgs,
  ...
}:
let
  mangohudConfig = pkgs.writers.writePython3Bin "mangohud-config" { flakeIgnore = [ "E501" ]; } (
    builtins.readFile ./config.py
  );
in
{
  home-manager.users.keewai = {
    imports = [ (paletteHook "mangohud" "MangoHud/MangoHud.conf" mangohudConfig) ];

    programs.mangohud.enable = true;
  };
}
