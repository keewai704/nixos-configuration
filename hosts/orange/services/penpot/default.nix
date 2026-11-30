{
  lib,
  mkProxyLocation,
  pkgs,
  ...
}:

let
  inherit (import ../../settings.nix)
    penpotPort
    tailnetHostname
    tailnetOrigin
    ;

  penpotVersion = "2.19.5";
  penpotNetwork = "penpot";
  dataRoot = "/var/lib/penpot";
  assetsDir = "${dataRoot}/assets";
  postgresDir = "${dataRoot}/postgres";
  publicUri = "${tailnetOrigin}/penpot/";
  penpotFlags = "disable-registration disable-email-verification enable-prepl-server enable-mcp enable-access-tokens";
  maxBodySize = "367001600";

  databaseEnv = {
    PENPOT_DATABASE_URI = "postgresql://penpot-postgres/penpot";
    PENPOT_DATABASE_USERNAME = "penpot";
    PENPOT_DATABASE_PASSWORD = "penpot";
  };

  containerNames = [
    "penpot-admin-console"
    "penpot-backend"
    "penpot-exporter"
    "penpot-frontend"
    "penpot-mcp"
    "penpot-postgres"
    "penpot-valkey"
  ];

  networkOptions = name: [
    "--network=${penpotNetwork}"
    "--network-alias=${name}"
  ];
in
{
  age.secrets.penpot-secret-key = {
    file = ../../../../secrets/penpot-secret-key.age;
    mode = "0400";
    owner = "root";
    group = "root";
  };

  systemd.tmpfiles.settings.penpot = {
    "${dataRoot}".d = { };
    "${assetsDir}".d = { };
    "${postgresDir}".d = { };
  };

  virtualisation.docker = {
    enable = true;
    autoPrune = {
      enable = true;
      dates = "weekly";
    };
  };

  virtualisation.oci-containers.backend = "docker";

  virtualisation.oci-containers.containers = {
    penpot-frontend = {
      image = "penpotapp/frontend:${penpotVersion}";
      autoStart = true;
      ports = [ "127.0.0.1:${toString penpotPort}:8080" ];
      volumes = [ "${assetsDir}:/opt/data/assets" ];
      dependsOn = [
        "penpot-backend"
        "penpot-admin-console"
        "penpot-mcp"
        "penpot-exporter"
      ];
      environment = {
        PENPOT_FLAGS = penpotFlags;
        PENPOT_PUBLIC_URI = publicUri;
        PENPOT_HTTP_SERVER_MAX_BODY_SIZE = maxBodySize;
        PENPOT_ADMIN_CONSOLE_URI = "http://penpot-admin-console:3000";
      };
      extraOptions = networkOptions "penpot-frontend";
    };

    penpot-backend = {
      image = "penpotapp/backend:${penpotVersion}";
      autoStart = true;
      volumes = [ "${assetsDir}:/opt/data/assets" ];
      environmentFiles = [ "/run/agenix/penpot-secret-key" ];
      dependsOn = [
        "penpot-postgres"
        "penpot-valkey"
      ];
      environment = databaseEnv // {
        PENPOT_FLAGS = penpotFlags;
        PENPOT_PUBLIC_URI = publicUri;
        PENPOT_HTTP_SERVER_MAX_BODY_SIZE = maxBodySize;
        PENPOT_REDIS_URI = "redis://penpot-valkey/0";
        PENPOT_OBJECTS_STORAGE_BACKEND = "fs";
        PENPOT_OBJECTS_STORAGE_FS_DIRECTORY = "/opt/data/assets";
        PENPOT_TELEMETRY_ENABLED = "false";
      };
      extraOptions = networkOptions "penpot-backend";
    };

    penpot-admin-console = {
      image = "penpotapp/admin-console:${penpotVersion}";
      autoStart = true;
      environmentFiles = [ "/run/agenix/penpot-secret-key" ];
      dependsOn = [ "penpot-postgres" ];
      environment = databaseEnv // {
        PENPOT_PUBLIC_URI = publicUri;
        PENPOT_INTERNAL_URI = "http://penpot-frontend:8080";
      };
      extraOptions = networkOptions "penpot-admin-console";
    };

    penpot-mcp = {
      image = "penpotapp/mcp:${penpotVersion}";
      autoStart = true;
      extraOptions = networkOptions "penpot-mcp";
    };

    penpot-exporter = {
      image = "penpotapp/exporter:${penpotVersion}";
      autoStart = true;
      environmentFiles = [ "/run/agenix/penpot-secret-key" ];
      dependsOn = [ "penpot-valkey" ];
      environment = {
        PENPOT_FLAGS = penpotFlags;
        PENPOT_PUBLIC_URI = publicUri;
        PENPOT_INTERNAL_URI = "http://penpot-frontend:8080";
        PENPOT_REDIS_URI = "redis://penpot-valkey/0";
      };
      extraOptions = networkOptions "penpot-exporter";
    };

    penpot-postgres = {
      image = "postgres:15";
      autoStart = true;
      volumes = [ "${postgresDir}:/var/lib/postgresql/data" ];
      environment = databaseEnv // {
        POSTGRES_DB = "penpot";
        POSTGRES_USER = "penpot";
        POSTGRES_PASSWORD = "penpot";
        POSTGRES_INITDB_ARGS = "--data-checksums";
      };
      extraOptions = (networkOptions "penpot-postgres") ++ [ "--stop-signal=SIGINT" ];
    };

    penpot-valkey = {
      image = "valkey/valkey:8.1";
      autoStart = true;
      environment.VALKEY_EXTRA_FLAGS = "--maxmemory 128mb --maxmemory-policy volatile-lfu";
      extraOptions = networkOptions "penpot-valkey";
    };
  };

  systemd.services = {
    penpot-docker-network = {
      description = "Docker network dedicated to Penpot containers";
      after = [ "docker.service" ];
      requires = [ "docker.service" ];
      wantedBy = [ "multi-user.target" ];
      path = [ pkgs.docker ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        docker network inspect ${penpotNetwork} >/dev/null 2>&1 || docker network create ${penpotNetwork}
      '';
    };
  }
  // lib.genAttrs (map (name: "docker-${name}") containerNames) (_: {
    after = [ "penpot-docker-network.service" ];
    wants = [ "penpot-docker-network.service" ];
    serviceConfig.RestartSec = "5s";
    startLimitBurst = 60;
    startLimitIntervalSec = "30min";
  });

  services.nginx.virtualHosts.${tailnetHostname}.locations = {
    "= /penpot".return = "308 ${tailnetOrigin}/penpot/";
    "^~ /penpot/" = mkProxyLocation {
      port = penpotPort;
      path = "/";
    };
  };

  orange.healthMonitor = {
    units = [ "docker.service" ] ++ map (name: "docker-${name}.service") containerNames;
    loopbackPorts = [ penpotPort ];
  };
}
