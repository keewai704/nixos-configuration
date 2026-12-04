{ inputs, ... }:
{
  codingAgents.mcpServers.magicpath.url = "https://api.magicpath.ai/mcp";

  codingAgents.skills.magicpath = inputs.magicpath-agent-plugin + "/skills/magicpath";
}
