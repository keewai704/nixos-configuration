{
  fillTemplate,
  inputs,
  paletteHook,
  pkgs,
  updateJson,
  ...
}:
let
  theme = "material-you";

  statePath = "desktop-palette/state/pi";

  writeTheme = pkgs.writers.writePython3Bin "pi-theme" { flakeIgnore = [ "E501" ]; } (
    fillTemplate ./theme.py {
      "@theme@" = theme;
      "@statePath@" = statePath;
    }
  );
in
{
  home-manager.users.keewai = {
    imports = [ (paletteHook "pi" "${statePath}" writeTheme) ];

    home.activation.piTheme = inputs.home-manager.lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      settings="$HOME/.pi/agent/settings.json"
      run mkdir -p "$(dirname "$settings")"
      [ -s "$settings" ] || echo '{}' > "$settings"
      run ${updateJson} "$settings" --arg theme "${theme}" '.theme = $theme'
    '';
  };
}
