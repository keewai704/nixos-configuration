{
  config,
  inputs,
  lib,
  ...
}:
let
  skillRoot = ../../../../skills;
  hostSpecificSkills = [ "faster-whisper" ];
  localSkills = lib.subtractLists hostSpecificSkills (
    builtins.attrNames (builtins.readDir skillRoot)
  );
  upstreamSkills = {
    yomiyasu = inputs.yomiyasu + "/skills/yomiyasu";
    imozuru = inputs.imozuru + "/skills/imozuru";
  };

  skillLinks = lib.concatMapAttrs (name: source: {
    ".claude/skills/${name}" = {
      inherit source;
      force = true;
    };
    ".agents/skills/${name}" = {
      inherit source;
      force = true;
    };
  }) config.codingAgents.skills;
in
{
  options.codingAgents.skills = lib.mkOption {
    type = lib.types.attrsOf lib.types.path;
    default = { };
    description = "Skill directories linked into Claude Code, Codex, and Pi.";
  };

  config = {
    codingAgents.skills = lib.genAttrs localSkills (name: skillRoot + "/${name}") // upstreamSkills;

    home.file = skillLinks;
  };
}
