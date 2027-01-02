{ inputs, ... }:
{
  imports = [ inputs.opnix.nixosModules.default ];

  services.onepassword-secrets = {
    enable = true;
    secrets = {
      opencodeApiKey = {
        reference = "op://NixOS/OpenCode Go/credential";
        mode = "0400";
        owner = "keewai";
      };
      tinyfishApiKey = {
        reference = "op://NixOS/TinyFish/credential";
        mode = "0400";
        owner = "keewai";
      };
    };
  };
}
