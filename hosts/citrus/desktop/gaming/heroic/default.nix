{
  fillTemplate,
  inputs,
  lib,
  paletteHook,
  pkgs,
  updateJson,
  ...
}:
let
  directory = "/mnt/data/Games/Heroic";

  prefixDirectory = "${directory}/Prefixes";

  language = "ja";

  theme = "material-you.css";

  themeCss = pkgs.writers.writePython3Bin "heroic-theme" { flakeIgnore = [ "E501" ]; } (
    fillTemplate ./theme.py {
      "@theme@" = theme;
    }
  );

  settings = {
    defaultInstallPath = directory;
    defaultWinePrefix = prefixDirectory;
    defaultWinePrefixDir = prefixDirectory;
    inherit language;
    winePrefix = "${prefixDirectory}/shared";
  };
in
{
  home-manager.users.keewai = {
    imports = [ (paletteHook "heroic" "heroic/themes/${theme}" themeCss) ];

    home.packages = [ pkgs.heroic ];

    xdg.dataFile = {
      "applications/com.heroicgameslauncher.hgl.desktop" = {
        source = "${pkgs.heroic}/share/applications/com.heroicgameslauncher.hgl.desktop";
      };
      "icons/hicolor/scalable/apps/com.heroicgameslauncher.hgl.svg" = {
        source = "${pkgs.heroic}/share/icons/hicolor/scalable/apps/com.heroicgameslauncher.hgl.svg";
      };
    };

    home.activation.heroicSettings = inputs.home-manager.lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      config="''${XDG_CONFIG_HOME:-$HOME/.config}/heroic/config.json"
      store="''${XDG_CONFIG_HOME:-$HOME/.config}/heroic/store/config.json"
      themes="''${XDG_CONFIG_HOME:-$HOME/.config}/heroic/themes"

      run mkdir -p ${directory} ${prefixDirectory} "$themes" "$(dirname "$config")" "$(dirname "$store")"

      [ -s "$config" ] || echo '{}' > "$config"
      run ${updateJson} "$config" --argjson settings ${lib.escapeShellArg (builtins.toJSON settings)} \
        --arg themes "$themes" \
        '.defaultSettings = ((.defaultSettings // {}) + $settings)
          | .defaultSettings.customThemesPath = $themes
          | .version = (.version // "v0")'

      [ -s "$store" ] || echo '{}' > "$store"
      run ${updateJson} "$store" --arg language ${lib.escapeShellArg language} --arg theme ${lib.escapeShellArg theme} \
        '.language = $language
          | .theme = $theme
          | if has("settings") then .settings.language = $language else . end'
    '';
  };
}
