{
  config,
  cudaPkgs,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  display = pkgs.writeShellApplication {
    name = "sunshine-display";
    runtimeInputs = [
      config.programs.hyprland.package
      pkgs.jq
    ];
    text = builtins.readFile ./display.sh;
  };

  bigPicture = pkgs.writeShellApplication {
    name = "sunshine-big-picture";
    runtimeInputs = [
      config.programs.steam.package
      pkgs.procps
      pkgs.util-linux
    ];
    text = builtins.readFile ./big-picture.sh;
  };

  app = name: mode: extraPrep: {
    inherit name;
    prep-cmd = [
      {
        do = "${lib.getExe display} ${mode}";
        undo = "${lib.getExe display} restore";
      }
    ]
    ++ extraPrep;
  };
in
{
  services.sunshine = {
    enable = true;
    package = cudaPkgs.sunshine.overrideAttrs (old: {
      src = inputs.sunshine;
      ui = old.ui.overrideAttrs { src = inputs.sunshine; };
      env = old.env // {
        COMMIT = inputs.sunshine.rev;
      };
    });
    openFirewall = true;
    settings = {
      capture = "wlr";
      hevc_mode = "2";
      output_name = "sunshine";
      usb_wired_streaming_enabled = "enabled";
    };
    applications.apps = [
      (app "拡張ディスプレイ" "extend" [ ])
      (app "このディスプレイのみ" "only" [
        {
          do = "${lib.getExe bigPicture} open";
          undo = "${lib.getExe bigPicture} close";
        }
      ])
      (app "ミラー" "mirror" [ ])
    ];
  };

  services.usbmuxd.enable = true;

  systemd.user.services.sunshine.serviceConfig.ExecStopPost = "-${lib.getExe display} restore";
}
