{
  inputs,
  pkgs,
  sharedInstructions,
  ...
}:
{
  programs.codex = {
    enable = true;
    mutableSettings = true;
    package = inputs.codex.packages.${pkgs.stdenv.hostPlatform.system}.default;
    settings.developer_instructions =
      builtins.readFile ./codex-instructions.md + "\n" + sharedInstructions;
  };
}
