{
  cudaPkgs,
  inputs,
  lib,
  mkClientAllowlist,
  pkgs,
  ...
}:
let
  inherit (import ../../settings.nix)
    gpuApiClients
    qwen4BackendPort
    qwen4Port
    tailnetHostname
    ;

  allowlist = mkClientAllowlist "$qwen4_server_allowed" gpuApiClients;
  stateDirectory = "/var/lib/qwen4-server";
  modelDirectory = "${stateDirectory}/models";
  backendAddress = "127.0.0.1:${toString qwen4BackendPort}";
  systemctl = lib.getExe' pkgs.systemd "systemctl";
  gpuServices = [
    "plamo-server.service"
    "stt-server.service"
    "immich-machine-learning.service"
  ];

  llamaCpp = import ./llama-cpp.nix { inherit cudaPkgs inputs lib; };

  model = "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf";
  ngramTable = "ngram/Qwen4-35B-A3B-ngram-BF16.gguf";
  projector = "mmproj-Qwen4-35B-A3B-BF16.gguf";

  fetchModels = pkgs.writeShellApplication {
    name = "qwen4-fetch-models";
    runtimeInputs = [ pkgs.python3Packages.huggingface-hub ];
    text = ''
      mkdir -p ${modelDirectory}
      cd ${modelDirectory}
      [[ -f ${model} ]] ||
        hf download ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF ${model} --local-dir .
      [[ -f ${ngramTable} ]] ||
        hf download ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF ${ngramTable} --local-dir .
      [[ -f ${projector} ]] ||
        hf download ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF ${projector} --local-dir .
    '';
  };

  resumeGpuServices = pkgs.writeShellScript "qwen4-resume-gpu-services" ''
    ${systemctl} is-active --quiet gpu-workloads.target &&
      ${systemctl} start --no-block plamo-server.service stt-server.service
    exit 0
  '';
in
{
  users.groups.qwen4 = { };

  users.users.qwen4 = {
    description = "Qwen4 35B A3B server";
    group = "qwen4";
    isSystemUser = true;
  };

  systemd.services = {
    qwen4-server = {
      description = "Qwen4 35B A3B server";
      after = [ "network-online.target" ] ++ gpuServices;
      wants = [ "network-online.target" ];
      conflicts = gpuServices;
      unitConfig.StopWhenUnneeded = true;
      environment.HOME = stateDirectory;
      serviceConfig = {
        ExecStartPre = lib.getExe fetchModels;
        ExecStart = lib.escapeShellArgs [
          (lib.getExe' llamaCpp "llama-server")
          "--host"
          "127.0.0.1"
          "--port"
          (toString qwen4BackendPort)
          "--model"
          "${modelDirectory}/${model}"
          "--ple"
          "${modelDirectory}/${ngramTable}"
          "--mmproj"
          "${modelDirectory}/${projector}"
          "--no-mmproj-offload"
          "--alias"
          "qwen4-35b-a3b"
          "--flash-attn"
          "on"
          "--fit"
          "on"
          "--fit-ctx"
          "262144"
          "--no-op-offload"
          "--cache-ram"
          "0"
          "--load-mode"
          "mmap"
          "--lazy-mode"
          "on"
          "--n-gpu-layers"
          "99"
          "--n-cpu-moe"
          "40"
          "--cache-type-k"
          "q4_0"
          "--cache-type-v"
          "q4_0"
          "--batch-size"
          "2048"
          "--ubatch-size"
          "64"
          "--threads"
          "8"
          "--parallel"
          "1"
          "--jinja"
          "--temp"
          "1.0"
          "--top-p"
          "0.95"
          "--top-k"
          "20"
          "--min-p"
          "0.0"
          "--reasoning-effort"
          "high"
        ];
        ExecStartPost = "${lib.getExe pkgs.curl} --silent --fail --output /dev/null --retry 590 --retry-all-errors --retry-delay 1 --retry-max-time 590 http://${backendAddress}/health";
        ExecStopPost = "+${resumeGpuServices}";
        TimeoutStartSec = "infinity";
        User = "qwen4";
        Group = "qwen4";
        StateDirectory = "qwen4-server";
        LimitMEMLOCK = "infinity";
        Restart = "on-failure";
        RestartSec = "5s";
      };
    };

    qwen4-server-proxy = {
      description = "Start Qwen4 35B A3B on demand";
      requires = [ "qwen4-server.service" ];
      after = [ "qwen4-server.service" ];
      serviceConfig = {
        ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd --exit-idle-time=15min ${backendAddress}";
        DynamicUser = true;
      };
    };
  };

  systemd.sockets.qwen4-server-proxy.socketConfig.ListenStream = "127.0.0.1:${toString qwen4Port}";

  services.nginx = {
    appendHttpConfig = allowlist.map;

    virtualHosts.${tailnetHostname}.locations."^~ /qwen4/" = {
      proxyPass = "http://127.0.0.1:${toString qwen4Port}/";
      extraConfig = allowlist.deny + ''
        proxy_buffering off;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
      '';
    };
  };
}
