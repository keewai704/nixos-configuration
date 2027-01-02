{ config, inputs, ... }:
let
  cfg = config.services.onepassword-secrets;
in
{
  imports = [ inputs.opnix.nixosModules.default ];

  services.onepassword-secrets = {
    enable = true;
    secrets = {
      opencodeApiKey = {
        reference = "op://NixOS/OpenCode Go API Key/credential";
        mode = "0400";
        owner = "keewai";
      };
      tinyfishApiKey = {
        reference = "op://NixOS/TinyFish API Key/credential";
        mode = "0400";
        owner = "keewai";
      };
    };
  };

  system.preSwitchChecks.onepasswordToken = ''
    case "''${2-}" in
      switch | test)
        if [ ! -s ${cfg.tokenFile} ]; then
          echo "${cfg.tokenFile} is missing. Run this as your own user first:" >&2
          echo "  nix run --accept-flake-config .#onepassword-provision" >&2
          exit 1
        fi
        ;;
    esac
  '';
}
