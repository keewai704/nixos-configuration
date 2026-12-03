{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  home = "/mnt/data/lumine2";
  port = "8471";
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
      substituteInPlace pyproject.toml \
        --replace-fail 'lumine2_client.run:main' 'lumine2_client.linux:main'
    '';

    build-system = [ pkgs.python3Packages.setuptools ];
    dependencies = with pkgs.python3Packages; [
      evdev
      gymnasium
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
in
{
  hardware.uinput.enable = true;
  users.users.keewai.extraGroups = [ "uinput" ];

  home-manager.users.keewai.home.packages = [
    client
    server
  ];
}
