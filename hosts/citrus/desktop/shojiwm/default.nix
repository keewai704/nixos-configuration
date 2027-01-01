{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  session =
    pkgs.writeTextFile {
      name = "shojiwm-uwsm";
      destination = "/share/wayland-sessions/shojiwm-uwsm.desktop";
      text = ''
        [Desktop Entry]
        Name=ShojiWM (UWSM)
        Comment=Start the ShojiWM Wayland compositor under systemd
        Exec=${lib.getExe config.programs.uwsm.package} start -F -e -D ShojiWM -- /run/current-system/sw/bin/shojiwm-session
        Type=Application
      '';
    }
    // {
      providedSessions = [ "shojiwm-uwsm" ];
    };

  shojiConfig = pkgs.runCommand "shojiwm-config" { } ''
    mkdir $out
    cp -r ${inputs.shojiwm}/packages/config/src $out/src
    chmod -R u+w $out
    substituteInPlace $out/src/index.tsx --replace-fail "export default COMPOSITOR;" ""
    cat ${./citrus.tsx} >> $out/src/index.tsx
  '';

  ipc = pkgs.writers.writePython3Bin "shojiwm-ipc" { } (builtins.readFile ./ipc.py);
in
{
  imports = [
    inputs.shojiwm.nixosModules.default
    ./shoji-bar.nix
  ];

  programs.shojiwm.enable = true;
  programs.uwsm.enable = true;
  programs.xwayland.enable = true;

  _module.args.shojiwmIpc = ipc;

  services.displayManager = {
    sessionPackages = [ session ];
    sddm = {
      enable = true;
      wayland.enable = true;
    };
    autoLogin = {
      enable = true;
      user = "keewai";
    };
    defaultSession = "shojiwm-uwsm";
  };

  services.graphical-desktop.enable = true;
  security.polkit.enable = true;

  home-manager.users.keewai = {
    xdg.configFile."shojiwm" = {
      source = shojiConfig;
      recursive = true;
    };

    home.packages = [
      ipc
      pkgs.cliphist
      pkgs.grim
      pkgs.libnotify
      pkgs.playerctl
      pkgs.satty
      pkgs.slurp
      pkgs.xdg-utils
    ];
  };
}
