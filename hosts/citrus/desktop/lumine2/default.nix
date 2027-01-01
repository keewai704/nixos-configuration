{
  config,
  inputs,
  lib,
  pkgs,
  shojiwmIpc,
  ...
}:
let
  home = "/mnt/data/lumine2";
  port = "8471";
  thinkingSteps = 60;
  envFile = "${home}/game.env";
  cuda = pkgs.cudaPackages_13_0;

  serverScript = pkgs.writeShellApplication {
    name = "lumine2-server-run";
    runtimeInputs = [
      config.programs.gamemode.package
      pkgs.python3Packages.huggingface-hub
      pkgs.rsync
      pkgs.systemd
    ];
    text = builtins.readFile ./server.sh;
  };

  server = pkgs.buildFHSEnv {
    name = "lumine2-server";
    targetPkgs = _: [
      cuda.backendStdenv.cc
      config.hardware.nvidia.package.bin
      pkgs.curl
      pkgs.git
      pkgs.uv
      pkgs.zlib
    ];
    profile = ''
      export LUMINE2_HOME=''${LUMINE2_HOME:-${home}}
      export LUMINE2_PORT=${port}
      export LUMINE2_SERVER_SRC=${inputs.lumine2}/server
      export LUMINE2_ENGINE_SRC=${./engine}
      export CUDA_HOME=${cuda.cudatoolkit}
      export LD_LIBRARY_PATH=/run/opengl-driver/lib
      export TRITON_LIBCUDA_PATH=/run/opengl-driver/lib
      export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
    '';
    runScript = lib.getExe serverScript;
  };

  client = pkgs.python3Packages.buildPythonApplication {
    pname = "lumine2-client";
    version = inputs.lumine2.shortRev;
    pyproject = true;
    src = "${inputs.lumine2}/client";

    postPatch = ''
      cp ${./linux.py} lumine2_client/linux.py
      cp ${./textlog.py} lumine2_client/textlog.py
      cp ${./dqm4_en.txt} prompts/games/dqm4_en.txt
      substituteInPlace pyproject.toml \
        --replace-fail 'lumine2_client.run:main' 'lumine2_client.linux:main'
    '';

    build-system = [ pkgs.python3Packages.setuptools ];
    dependencies = with pkgs.python3Packages; [
      gymnasium
      jeepney
      numpy
      opencv4
      orjson
      psutil
      requests
    ];
    pythonRemoveDeps = [ "opencv-python" ];

    makeWrapperArgs = [
      "--prefix"
      "PATH"
      ":"
      (lib.makeBinPath [ pkgs.grim ])
      "--set-default"
      "LUMINE2_HOME"
      home
      "--set-default"
      "LUMINE2_DEFAULT_CONFIG"
      "${inputs.lumine2}/client/config.json"
      "--set-default"
      "MODEL_API_URL"
      "http://127.0.0.1:${port}/v1/chat/completions"
    ];

    meta.mainProgram = "lumine2-client";
  };

  game = pkgs.writers.writePython3Bin "lumine2-game" {
    libraries = [ pkgs.python3Packages.evdev ];
    makeWrapperArgs = [
      "--prefix"
      "PATH"
      ":"
      (lib.makeBinPath [ shojiwmIpc ])
    ];
    flakeIgnore = [
      "E501"
      "W503"
    ];
  } (builtins.readFile ./game.py);

  prune = pkgs.writeShellApplication {
    name = "lumine2-prune";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
    ];
    text = builtins.readFile ./prune.sh;
  };

  summarize = pkgs.writeShellApplication {
    name = "lumine2-summarize";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.gnused
      pkgs.libnotify
      pkgs.systemd
    ];
    text = builtins.readFile ./summarize.sh;
  };

  sg = "/run/wrappers/bin/sg";
  target = "lumine2.target";
  weekdays = "Mon..Fri";
  systemctl = lib.getExe' pkgs.systemd "systemctl";

  member = lib.recursiveUpdate {
    Unit.PartOf = [ target ];
    Install.WantedBy = [ target ];
  };

  timer = description: calendar: {
    Unit.Description = description;
    Timer.OnCalendar = calendar;
    Install.WantedBy = [ "timers.target" ];
  };

  oneshot = description: command: {
    Unit.Description = description;
    Service = {
      Type = "oneshot";
      ExecStart = command;
    };
  };
in
{
  hardware.uinput.enable = true;
  users.users.keewai.extraGroups = [ "uinput" ];

  systemd = {
    timers.lumine2-wake = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "${weekdays} 08:57";
        WakeSystem = true;
      };
    };
    services.lumine2-wake = {
      description = "Wake Citrus before Lumine 2 plays";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe' pkgs.coreutils "true";
      };
    };
  };

  home-manager.users.keewai = {
    home.packages = [
      client
      game
      server
      pkgs.gamescope
    ];

    systemd.user = {
      targets.lumine2.Unit.Description = "Lumine 2 gameplay";

      services = {
        lumine2-server = member {
          Unit.Description = "Lumine 2 inference server";
          Service = {
            Restart = "on-failure";
            RestartSec = 15;
            ExecStart = "${lib.getExe server} --force-thinking-steps ${toString thinkingSteps}";
            TimeoutStopSec = 60;
          };
        };

        lumine2-game = member {
          Unit = {
            Description = "Game for Lumine 2";
            After = [ "lumine2-server.service" ];
          };
          Service = {
            Type = "oneshot";
            EnvironmentFile = [ "-${envFile}" ];
            RemainAfterExit = true;
            ExecStart = "${sg} uinput -c '${lib.getExe game} start'";
            ExecStop = "${lib.getExe game} stop";
            TimeoutStartSec = 900;
            TimeoutStopSec = 120;
          };
        };

        lumine2-client = member {
          Unit = {
            Description = "Lumine 2 game client";
            After = [ "lumine2-game.service" ];
            Requires = [ "lumine2-game.service" ];
            StartLimitIntervalSec = 0;
          };
          Service = {
            EnvironmentFile = [ "-${envFile}" ];
            ExecStart = "${sg} uinput -c '${lib.getExe client} --game $LUMINE2_GAME'";
            Restart = "on-failure";
            RestartSec = 10;
          };
        };

        lumine2-start = oneshot "Start Lumine 2" "${systemctl} --user start ${target}";
        lumine2-stop = oneshot "Stop Lumine 2" "${systemctl} --user stop ${target}";
        lumine2-summary = oneshot "Summarize Lumine 2 play" "${lib.getExe summarize} 30min";
        lumine2-prune =
          lib.recursiveUpdate (oneshot "Delete Lumine 2 execution logs older than a day" (lib.getExe prune))
            {
              Service.Environment = [ "LUMINE2_HOME=${home}" ];
            };
      };

      timers = {
        lumine2-start = timer "Start Lumine 2 every morning and night" [
          "Mon..Sun 09:00"
          "Mon..Sun 23:00"
        ];
        lumine2-stop = timer "Stop Lumine 2 every morning for maintenance" [
          "Mon..Sun 07:00"
        ];
        lumine2-summary = timer "Summarize Lumine 2 play every 30 minutes" [
          "Mon..Sun 09..16:30"
          "Mon..Sun 10..17:00"
          "Mon..Sun 23:30"
          "Mon..Sun 00..06:30"
          "Mon..Sun 01..07:00"
        ];
        lumine2-prune = timer "Prune Lumine 2 execution logs" "hourly";
      };
    };
  };
}
