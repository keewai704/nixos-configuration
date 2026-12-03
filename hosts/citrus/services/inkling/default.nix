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
    inklingBackendPort
    inklingPort
    tailnetHostname
    ;

  allowlist = mkClientAllowlist "$inkling_server_allowed" gpuApiClients;
  cacheDirectory = "/var/cache/inkling-server";
  modelDirectory = "${cacheDirectory}/models";
  backendAddress = "127.0.0.1:${toString inklingBackendPort}";
  systemctl = lib.getExe' pkgs.systemd "systemctl";
  gpuServices = [
    "plamo-server.service"
    "stt-server.service"
    "immich-machine-learning.service"
  ];

  llamaCpp = import ./llama-cpp.nix { inherit cudaPkgs inputs lib; };

  model = "Inkling-2-Mini-Unbound-Uncensored-v3.1-GSQ-RCO-IQ3_XXS.gguf";
  projector = "mmproj-Inkling-2-Mini-Q8_0.gguf";

  fetchModels = pkgs.writeShellApplication {
    name = "inkling-fetch-models";
    runtimeInputs = [ pkgs.python3Packages.huggingface-hub ];
    text = ''
      mkdir -p ${modelDirectory}
      cd ${modelDirectory}
      [[ -f ${model} ]] ||
        hf download Abiray/Inkling-2-Mini-Unbound-Uncensored-v3.1-GSQ-RCO-GGUF ${model} --local-dir .
      [[ -f ${projector} ]] ||
        hf download nokeepai/Inkling-2-Mini-Unbound-GGUF ${projector} --local-dir .
    '';
  };

  resumeGpuServices = pkgs.writeShellScript "inkling-resume-gpu-services" ''
    ${systemctl} is-active --quiet gpu-workloads.target &&
      ${systemctl} start --no-block plamo-server.service stt-server.service
    exit 0
  '';
in
{
  systemd.services = {
    inkling-server = {
      description = "Inkling 2 Mini Unbound server";
      after = [ "network-online.target" ] ++ gpuServices;
      wants = [ "network-online.target" ];
      conflicts = gpuServices;
      unitConfig.StopWhenUnneeded = true;
      environment.HOME = cacheDirectory;
      serviceConfig = {
        ExecStartPre = lib.getExe fetchModels;
        ExecStart = lib.escapeShellArgs [
          (lib.getExe' llamaCpp "llama-server")
          "--host"
          "127.0.0.1"
          "--port"
          (toString inklingBackendPort)
          "--model"
          "${modelDirectory}/${model}"
          "--mmproj"
          "${modelDirectory}/${projector}"
          "--alias"
          "inkling-2-mini-unbound"
          "--ctx-size"
          "262144"
          "--flash-attn"
          "on"
          "--fit"
          "on"
          "--no-op-offload"
          "--cache-type-k"
          "q4_0"
          "--cache-type-v"
          "q4_0"
          "--threads"
          "8"
          "--parallel"
          "1"
          "--jinja"
          "--temp"
          "0.6"
          "--top-p"
          "1.0"
          "--reasoning-budget"
          "4096"
        ];
        ExecStartPost = "${lib.getExe pkgs.curl} --silent --fail --output /dev/null --retry 590 --retry-all-errors --retry-delay 1 --retry-max-time 590 http://${backendAddress}/health";
        ExecStopPost = "+${resumeGpuServices}";
        TimeoutStartSec = "infinity";
        DynamicUser = true;
        CacheDirectory = "inkling-server";
        LimitMEMLOCK = "infinity";
        Restart = "on-failure";
        RestartSec = "5s";
      };
    };

    inkling-server-proxy = {
      description = "Start Inkling 2 Mini Unbound on demand";
      requires = [ "inkling-server.service" ];
      after = [ "inkling-server.service" ];
      serviceConfig = {
        ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd --exit-idle-time=15min ${backendAddress}";
        DynamicUser = true;
      };
    };
  };

  systemd.sockets.inkling-server-proxy.socketConfig.ListenStream =
    "127.0.0.1:${toString inklingPort}";

  services.nginx = {
    appendHttpConfig = allowlist.map;

    virtualHosts.${tailnetHostname}.locations."^~ /inkling/" = {
      proxyPass = "http://127.0.0.1:${toString inklingPort}/";
      extraConfig = allowlist.deny + ''
        proxy_buffering off;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
      '';
    };
  };
}
