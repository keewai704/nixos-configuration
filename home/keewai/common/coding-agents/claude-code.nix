{
  inputs,
  lib,
  pkgs,
  sharedInstructions,
  ...
}:
let
  japaneseGuard = "${lib.getExe pkgs.python3} ${inputs.claude-code-japanese-guard}/hooks/japanese-guard.py";
  japaneseGuardHook = {
    type = "command";
    command = japaneseGuard;
  };
in
{
  programs.claude-code = {
    enable = true;
    mutableSettings = true;
    package = inputs.claude-code.packages.${pkgs.stdenv.hostPlatform.system}.default;
    settings = {
      autoCompactWindow = 400000;
      env.CLAUDE_CODE_SIMPLE_SYSTEM_PROMPT = "1";
      hooks = {
        Stop = [ { hooks = [ japaneseGuardHook ]; } ];
        PreToolUse = [
          {
            matcher = "mcp__.*__wrap_up";
            hooks = [ japaneseGuardHook ];
          }
        ];
      };
    };
  };

  home.file.".claude/CLAUDE.md".text = sharedInstructions;
}
