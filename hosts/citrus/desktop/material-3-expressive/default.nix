{
  inputs,
  lib,
  pkgs,
  ...
}:
let
  source = inputs.material-3-expressive-kde;
  inherit (pkgs) kdePackages;

  python = pkgs.python3.withPackages (_: [ pkgs.kde-material-you-colors ]);

  seedPalette = lib.importJSON (
    pkgs.runCommand "seed-palette.json"
      {
        nativeBuildInputs = [
          pkgs.util-linux
          python
        ];
      }
      ''
        HOME=$TMPDIR python3 ${./palette.py} ${../wallpaper.png} > $out
      ''
  );

  unionStyle = pkgs.runCommand "union-style-m3e" { } ''
    cp -r ${source}/union-style/m3e $out
    chmod -R u+w $out
    rm $out/contents/css/roles.css
    substituteInPlace $out/contents/css/style.css \
      --replace-fail /usr/share/union ${kdePackages.union}/share/union
  '';

  font = pkgs.runCommand "google-sans-flex" { } ''
    install -Dm644 ${inputs.google-sans-flex} $out/share/fonts/truetype/GoogleSansFlex.ttf
  '';

  roles = pkgs.writeShellApplication {
    name = "m3e-roles";
    runtimeInputs = [
      kdePackages.kconfig
      pkgs.python3
    ];
    text = "exec python3 ${source}/union-style/m3e-roles";
  };

  scripts = pkgs.runCommand "material-3-expressive-scripts" { } ''
    install -Dm644 ${./palette.py} $out/palette.py
    install -Dm644 ${./apply.py} $out/apply.py
  '';

  apply = pkgs.writeShellApplication {
    name = "material-3-expressive-apply";
    runtimeInputs = [
      pkgs.dconf
      pkgs.python3
      pkgs.util-linux
    ];
    text = ''
      exec flock "$XDG_RUNTIME_DIR/material-3-expressive.lock" \
        python3 ${scripts}/apply.py ${lib.getExe roles}
    '';
  };

  follow = pkgs.writers.writePython3Bin "material-3-expressive-follow" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./follow.py);

  breezeColors = pkgs.runCommand "breeze-gtk-colors" { } ''
    grep -rhoE '@[a-z_]+_breeze' ${kdePackages.breeze-gtk}/share/themes/Breeze/gtk-3.0 \
      | sed 's/^@//; s/_breeze$//' | sort -u > $out
  '';

  gtkColors = pkgs.writers.writePython3Bin "gtk-colors" { flakeIgnore = [ "E501" ]; } (
    builtins.readFile ./gtk-colors.py
  );

  gtkHook = pkgs.writeShellScriptBin "gtk-palette" ''
    exec ${lib.getExe gtkColors} ${breezeColors}
  '';

  kittyColors = pkgs.writers.writePython3Bin "kitty-palette" { flakeIgnore = [ "E501" ]; } ''
    import json
    import os
    import subprocess
    import sys
    from pathlib import Path

    c = json.load(sys.stdin)
    ansi = ["background", "red", "green", "yellow", "blue", "accent", "accentHover", "text"]
    bright = ["border", *ansi[1:]]
    colors = {
        "background": c["background"],
        "foreground": c["text"],
        "cursor": c["accent"],
        "cursor_text_color": c["accentText"],
        "selection_background": c["accent"],
        "selection_foreground": c["accentText"],
        "url_color": c["blue"],
        "active_border_color": c["accent"],
        "inactive_border_color": c["border"],
        "active_tab_background": c["accent"],
        "active_tab_foreground": c["accentText"],
        "inactive_tab_background": c["surface"],
        "inactive_tab_foreground": c["textMuted"],
        **{f"color{index}": c[name] for index, name in enumerate(ansi + bright)},
    }

    state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    path = state / "desktop-palette/kitty.conf"
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".tmp")
    temporary.write_text("".join(f"{key} {value}\n" for key, value in colors.items()))
    temporary.replace(path)
    subprocess.run(["${lib.getExe' pkgs.procps "pkill"}", "-USR1", "-u", str(os.getuid()), "-x", r"\.?kitty(-wrapped)?"], check=False)
  '';

  paletteHook =
    name: target: script:
    let
      hook = lib.getExe script;
      seed = pkgs.writeText "seed-palette.json" (builtins.toJSON seedPalette);
    in
    {
      xdg.configFile."desktop-palette/hooks/${name}".source = hook;
      home.activation."palette-${name}" =
        inputs.home-manager.lib.hm.dag.entryAfter [ "linkGeneration" ]
          ''
            [ -e "''${XDG_CONFIG_HOME:-$HOME/.config}/${target}" ] || run ${hook} < ${seed}
          '';
    };

  kdeglobals = [
    [
      "KDE"
      "widgetStyle"
      "Union"
    ]
    [
      "KDE"
      "unionStyle"
      "m3e"
    ]
    [
      "ColorEffects:Inactive"
      "ChangeSelectionColor"
      "false"
    ]
    [
      "Icons"
      "Theme"
      "Papirus-Dark"
    ]
  ]
  ++
    lib.mapAttrsToList
      (key: size: [
        "General"
        key
        "Google Sans Flex,${toString size},-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
      ])
      {
        font = 12;
        menuFont = 12;
        toolBarFont = 11;
        smallestReadableFont = 10;
      };
in
{
  _module.args = { inherit paletteHook seedPalette; };

  fonts.packages = [ font ];

  qt = {
    enable = true;
    platformTheme = "kde";
  };

  home-manager.users.keewai = {
    imports = [
      (paletteHook "gtk" "gtk-4.0/colors.css" gtkHook)
      (paletteHook "kitty" "../.local/state/desktop-palette/kitty.conf" kittyColors)
    ];

    home.packages = [
      kdePackages.union
      pkgs.kde-material-you-colors
    ];

    xdg.dataFile."union/styles/m3e" = {
      source = unionStyle;
      recursive = true;
    };

    xdg.configFile = {
      "gtk-3.0/m3e.css".source = "${source}/gtk-style/m3e.css";
      "gtk-4.0/m3e.css".source = "${source}/gtk-style/m3e.css";
      "gtk-4.0/m3e-gtk4.css".source = "${source}/gtk-style/m3e-gtk4.css";
    };

    gtk = {
      theme = {
        package = kdePackages.breeze-gtk;
        name = "Breeze";
      };
      gtk3.extraCss = ''
        @import 'colors.css';
        @import 'm3e.css';
      '';
      gtk4 = {
        theme = null;
        extraCss = ''
          @import 'colors.css';
          @import 'm3e-gtk4.css';
        '';
      };
    };

    programs.kitty.extraConfig = "include ~/.local/state/desktop-palette/kitty.conf";
    programs.btop.settings.color_theme = "TTY";
    programs.cava = {
      enable = true;
      settings.color.foreground = "'magenta'";
    };

    home.activation.material3Expressive =
      inputs.home-manager.lib.hm.dag.entryAfter [ "linkGeneration" ]
        ''
          roles="''${XDG_DATA_HOME:-$HOME/.local/share}/union/styles/m3e/contents/css/roles.css"
          [ -e "$roles" ] || run install -m644 ${source}/union-style/m3e/contents/css/roles.css "$roles"
          ${lib.concatMapStringsSep "\n" (
            entry:
            "run ${lib.getExe' kdePackages.kconfig "kwriteconfig6"} --file kdeglobals --group ${
              lib.escapeShellArgs [
                (lib.elemAt entry 0)
                "--key"
                (lib.elemAt entry 1)
                (lib.elemAt entry 2)
              ]
            }"
          ) kdeglobals}
        '';

    systemd.user = {
      services = {
        material-3-expressive-follow = {
          Unit = {
            Description = "Follow the shoji-bar-4 color settings";
            Before = [ "kde-material-you-colors.service" ];
          };
          Service = {
            Type = "oneshot";
            ExecStart = "${lib.getExe follow} ${lib.getExe apply}";
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };

        kde-material-you-colors = {
          Unit = {
            Description = "Material You colors for KDE and GTK applications";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Service = {
            Environment = [
              "PATH=${
                lib.makeBinPath [
                  kdePackages.kconfig
                  kdePackages.plasma-workspace
                  pkgs.bash
                  pkgs.coreutils
                  pkgs.dbus
                  pkgs.util-linux
                ]
              }"
            ];
            ExecStart = lib.getExe pkgs.kde-material-you-colors;
            Restart = "on-failure";
            RestartSec = 5;
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };
      };

      paths.material-3-expressive-follow = {
        Unit.Description = "Watch the shoji-bar-4 settings";
        Path.PathChanged = "%S/shoji-bar-4/settings.json";
        Install.WantedBy = [ "graphical-session.target" ];
      };

      timers.material-3-expressive-follow = {
        Unit.Description = "Switch between light and dark with shoji-bar-4";
        Timer.OnCalendar = [
          "07:00"
          "19:00"
        ];
        Timer.AccuracySec = "1s";
        Install.WantedBy = [ "timers.target" ];
      };
    };
  };
}
