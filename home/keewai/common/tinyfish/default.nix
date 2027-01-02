{ osConfig, pkgs, ... }:
let
  headers = pkgs.writers.writePython3 "tinyfish-mcp-headers" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./headers.py);
  headersHelper = pkgs.writeShellScript "tinyfish-mcp-headers-onepassword" ''
    TINYFISH_API_KEY_FILE=${osConfig.services.onepassword-secrets.secretPaths.tinyfishApiKey} exec ${headers}
  '';
in
{
  codingAgents.mcpServers.tinyfish = {
    url = "https://agent.tinyfish.ai/mcp";
    headersHelper = "${headersHelper}";
  };
}
