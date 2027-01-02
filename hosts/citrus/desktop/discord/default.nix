{
  paletteHook,
  inputs,
  lib,
  pkgs,
  updateJson,
  ...
}:
let
  system24 = "https://refact0r.github.io/system24/build/system24.css";

  quickCss = pkgs.writers.writePython3Bin "equicord-quick-css" { flakeIgnore = [ "E501" ]; } (
    builtins.readFile ./quick-css.py
  );
in
{
  home-manager.users.keewai = {
    imports = [ (paletteHook "discord" "Equicord/settings/quickCss.css" quickCss) ];

    home.activation.equicordDropSystem24 =
      inputs.home-manager.lib.hm.dag.entryAfter [ "linkGeneration" ]
        ''
          settings="''${XDG_CONFIG_HOME:-$HOME/.config}/Equicord/settings/settings.json"
          if [ -s "$settings" ]; then
            run ${updateJson} "$settings" --arg link ${lib.escapeShellArg system24} '.themeLinks |= ((. // []) - [$link])'
          fi
        '';

    home.packages = [
      (
        let
          discord = pkgs.discord.override {
            withEquicord = true;
            inherit (inputs.nixcord.packages.${pkgs.stdenv.hostPlatform.system}) equicord;
          };
        in
        discord.override {
          unwrappedDiscord = discord.unwrappedDiscord.overrideAttrs (old: {
            nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.jq ];
            postInstall = (old.postInstall or "") + ''
              for app in $out/opt/*/; do
                jq --arg root "''${app}modules" '. + { disableUpdater: true, localModulesRoot: $root }' \
                  "$app/resources/build_info.json" > build_info.json
                install -m444 build_info.json "$app/resources/build_info.json"
              done
            '';
          });
        }
      )
    ];
  };
}
