{
  config,
  lib,
  piAuth,
  piBlackholeJson,
  pkgs,
  ...
}:
let
  cfg = config.codingAgents;

  isHttp = server: server.url != null;

  claudeMcpServers = lib.mapAttrs (
    _: server:
    if isHttp server then
      {
        type = "http";
        inherit (server) url;
      }
      // lib.optionalAttrs (server.headersHelper != null) { inherit (server) headersHelper; }
    else
      {
        type = "stdio";
        inherit (server) command args env;
      }
  ) cfg.mcpServers;

  codexMcpServers = lib.mapAttrs (
    _: server:
    if isHttp server then
      {
        inherit (server) url;
      }
      // lib.optionalAttrs (server.headersHelper != null) { http_headers_helper = server.headersHelper; }
    else
      {
        inherit (server) command args env;
      }
  ) cfg.mcpServers;

  piMcpServers = lib.mapAttrs (
    name: server:
    if isHttp server then
      {
        inherit (server) url;
      }
      // lib.optionalAttrs (server.headersHelper != null) {
        headers.Authorization = "!${pkgs.writeShellScript "pi-mcp-${name}-authorization" ''
          ${server.headersHelper} | ${lib.getExe pkgs.jq} -r .Authorization
        ''}";
      }
    else
      {
        inherit (server) command args env;
      }
  ) cfg.mcpServers;

  syncDocument = pkgs.writeText "coding-agent-sync.json" (
    builtins.toJSON {
      checks = lib.mapAttrs (_: server: server.headersHelper) (
        lib.filterAttrs (_: server: server.headersHelper != null) cfg.mcpServers
      );
      servers = {
        claude = claudeMcpServers;
        codex = codexMcpServers;
        pi = piMcpServers;
      };
    }
  );

  syncConfig = pkgs.writers.writePython3 "sync-coding-agent-config" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./sync-config.py);
in
{
  options.codingAgents.mcpServers = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options = {
          command = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
          };
          args = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
          };
          env = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            default = { };
          };
          url = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
          };
          headersHelper = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "Command that prints a JSON object of HTTP headers for an HTTP server.";
          };
        };
      }
    );
    default = { };
    description = "Stdio or HTTP MCP servers registered in Claude Code, Codex, and Pi user configuration. HTTP servers are registered only while their headersHelper succeeds.";
  };

  config = {
    assertions = lib.mapAttrsToList (name: server: {
      assertion = (server.command == null) != (server.url == null);
      message = "codingAgents.mcpServers.${name} needs exactly one of command or url.";
    }) cfg.mcpServers;

    programs.codex.settings.mcp_servers = lib.mkIf (cfg.mcpServers != { }) codexMcpServers;

    home.activation.codingAgentConfig =
      lib.hm.dag.entryAfter [ "writeBoundary" "codexMutableSettings" ]
        ''
          run ${syncConfig} ${syncDocument} ${piAuth} ${piBlackholeJson} ${lib.getExe pkgs.jaq}
        '';
  };
}
