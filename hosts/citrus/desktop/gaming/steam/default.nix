{
  config,
  fillTemplate,
  inputs,
  lib,
  paletteHook,
  pkgs,
  ...
}:
let
  theme = "SpaceTheme";

  quickCssWatcher = "quick-css-watcher";

  plugins =
    lib.mapAttrs' (input: source: {
      name =
        if lib.pathIsDirectory source then
          (lib.importJSON "${source}/plugin.json").name
        else
          lib.removePrefix "millennium-plugin-" input;
      value = source;
    }) (lib.filterAttrs (name: _: lib.hasPrefix "millennium-plugin-" name) inputs)
    // {
      ${quickCssWatcher} = pkgs.symlinkJoin {
        name = "millennium-${quickCssWatcher}";
        paths = [
          (pkgs.writeTextDir "plugin.json" (
            builtins.toJSON {
              name = quickCssWatcher;
              common_name = "Quick CSS Watcher";
              description = "Reloads quick.css whenever the file changes.";
              useBackend = false;
            }
          ))
          (pkgs.writeTextDir ".millennium/Dist/index.js" ''
            const pluginName = ${builtins.toJSON quickCssWatcher};
            (window.PLUGIN_LIST ||= {})[pluginName] ||= {};
            (async () => {
              window.PLUGIN_LIST[pluginName].__millennium_internal_plugin_name_do_not_use_or_change__ = pluginName;
              await window.MILLENNIUM_API.Millennium.callServerMethod("core", "Core_WatchQuickCss");
              MILLENNIUM_BACKEND_IPC.postMessage(1, { pluginName });
            })();
          '')
        ];
      };
    };

  settings = pkgs.writeText "millennium-settings.json" (
    builtins.toJSON {
      general.checkForPluginAndThemeUpdates = false;
      themes.activeTheme = theme;
      plugins.enabledPlugins = lib.attrNames plugins;
    }
  );

  fonts = lib.concatMapStringsSep ", " builtins.toJSON config.fonts.fontconfig.defaultFonts.sansSerif;

  quickCss = pkgs.writers.writePython3Bin "millennium-quick-css" { flakeIgnore = [ "E501" ]; } (
    fillTemplate ./quick-css.py {
      "@fonts@" = lib.escape [ "\\" "\"" ] fonts;
    }
  );

  applySettings = pkgs.writeShellApplication {
    name = "millennium-apply-settings";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
    ];
    text = ''
      dir="''${XDG_CONFIG_HOME:-$HOME/.config}/millennium"
      config="$dir/config.json"
      layers=(${settings})

      mkdir -p "$dir"
      if [ -s "$config" ]; then
        layers=("$config" "''${layers[@]}")
      fi

      merged="$(mktemp "$config.XXXXXX")"
      trap 'rm -f "$merged"' EXIT
      jq --slurp 'reduce .[] as $layer ({}; . * $layer)' "''${layers[@]}" > "$merged"
      mv "$merged" "$config"
    '';
  };
in
{
  programs.steam = {
    enable = true;
    package = pkgs.steamWithMillennium.override {
      extraProfile = ''
        ${lib.getExe applySettings} || true
        steam="$HOME/.local/share/Steam"
        [ ! -L "$steam/ubuntu12_32/libXtst.so.6" ] || rm "$steam/ubuntu12_32/libXtst.so.6"
        mkdir -p "$steam/ubuntu12_64"
        ln -sf ${pkgs.millennium}/lib/libmillennium_bootstrap_hhx64.so "$steam/ubuntu12_64/libXtst.so.6"
      '';
    };
    extraCompatPackages = [
      inputs.chaotic.unrestrictedPackages.${pkgs.stdenv.hostPlatform.system}.proton-cachyos-bin_edge
    ];
  };

  home-manager.users.keewai = {
    imports = [ (paletteHook "steam" "millennium/quick.css" quickCss) ];

    home.file.".local/share/Steam/millennium/themes/${theme}" = {
      source = inputs.millennium-theme-space;
      recursive = true;
    };

    xdg.dataFile = lib.mapAttrs' (
      name: source:
      let
        directory = lib.pathIsDirectory source;
      in
      {
        name = "millennium/plugins/${name}${lib.optionalString (!directory) ".star"}";
        value = {
          inherit source;
          recursive = directory;
        };
      }
    ) plugins;
  };
}
