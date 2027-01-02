{
  inputs,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  provider = "opencode-go";
  model = "deepseek-v4.1-flash";
  blackholeModel = {
    inherit provider;
    id = model;
    thinking = "low";
  };
  blackholeSettings = {
    model = blackholeModel;
    observerModel = blackholeModel;
    reflectorModel = blackholeModel;
    dropperModel = blackholeModel;
  };
  piBlackholeJson = pkgs.writeText "coding-agent-pi-blackhole.json" (
    builtins.toJSON blackholeSettings
  );

  piAuth = pkgs.writeText "pi-auth.json" (
    builtins.toJSON {
      opencode-go = {
        type = "api_key";
        key = "!${lib.getExe' pkgs.coreutils "cat"} ${osConfig.services.onepassword-secrets.secretPaths.opencodeApiKey}";
      };
    }
  );
in
{
  imports = [ inputs.pi.homeModules.default ];

  _module.args = { inherit piAuth piBlackholeJson; };

  programs.pi.coding-agent = {
    enable = true;
    extensions = [
      "${inputs.pi-blackhole}/index.ts"
      "${inputs.cc-safety-net}/dist/pi/index.js"
    ];
    settings = {
      defaultProjectTrust = "always";
      defaultProvider = provider;
      defaultModel = model;
      modelThinkingLevels."${provider}/${model}" = "max";
      defaultTools = [ "+codemode" ];
      codemode.mode = "only";
    };
  };
}
