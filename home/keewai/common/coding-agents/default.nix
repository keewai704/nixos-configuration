{
  imports = [
    ./claude-code.nix
    ./codex.nix
    ./mcp-servers.nix
    ./pi.nix
    ./skills.nix
  ];

  _module.args.sharedInstructions = builtins.readFile ./shared-instructions.md;
}
