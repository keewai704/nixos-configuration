{ pkgs, ... }:
{
  imports = [
    ./anime-game-launcher
    ./heroic
    ./mangohud
    ./modrinth.nix
    ./steam
  ];

  boot.kernelModules = [ "ntsync" ];

  powerManagement.cpuFreqGovernor = "powersave";

  environment.sessionVariables = {
    __GL_SHADER_DISK_CACHE_SIZE = "10737418240";
    __GL_SHADER_DISK_CACHE_SKIP_CLEANUP = "1";
  };

  users.users.keewai.extraGroups = [ "gamemode" ];

  programs.gamemode = {
    enable = true;
    enableRenice = true;
    settings.general = {
      renice = 10;
      defaultgov = "powersave";
      desiredgov = "performance";
    };
  };

  home-manager.users.keewai.home.packages = [ pkgs.ppsspp ];
}
