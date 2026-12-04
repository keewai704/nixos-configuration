{
  inputs,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  secretPath = osConfig.age.secrets.juice-api-key.path;
  headersHelper = pkgs.writeShellScript "juice-mcp-headers" ''
    [[ -s ${secretPath} ]] || exit 1
    exec ${lib.getExe pkgs.jq} -cn --rawfile key ${secretPath} '{Authorization: ("Bearer " + ($key | gsub("^\\s+|\\s+$";"")))}'
  '';
  juiceSkill = pkgs.runCommand "juice-skill" { } ''
    ${pkgs.unzip}/bin/unzip -j ${inputs.juice-plugin} 'juice/skills/juice/*' -d $out
  '';
in
{
  codingAgents.mcpServers.juice = {
    url = "https://api.tryjuice.ai/mcp";
    headersHelper = "${headersHelper}";
  };

  codingAgents.skills.juice = juiceSkill;
}
