{
  fillTemplate,
  lib,
  paletteHook,
  pkgs,
  ...
}:
let
  theme = "material-you";

  statePath = "desktop-palette/state/fcitx5";

  writeTheme = pkgs.writers.writePython3Bin "fcitx5-theme" { flakeIgnore = [ "E501" ]; } (
    fillTemplate ./theme.py {
      "@theme@" = theme;
      "@statePath@" = statePath;
      "@dbusSend@" = lib.getExe' pkgs.dbus "dbus-send";
    }
  );
in
{
  i18n.inputMethod.fcitx5.settings.addons.classicui.globalSection = {
    Theme = theme;
    DarkTheme = theme;
    UseDarkTheme = "False";
    Font = "Noto Sans CJK JP 10";
    MenuFont = "Noto Sans CJK JP 10";
    TrayFont = "Noto Sans CJK JP Bold 10";
  };

  home-manager.users.keewai.imports = [
    (paletteHook "fcitx5" "${statePath}" writeTheme)
  ];
}
