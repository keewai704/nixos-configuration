{ config, lib, ... }:
{
  programs._1password.enable = true;
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ "keewai" ];
  };

  home-manager.users.keewai = {
    services.polkit-gnome.enable = true;

    systemd.user.services.onepassword = {
      Unit = {
        Description = "1Password";
        After = [ "graphical-session.target" ];
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "${lib.getExe config.programs._1password-gui.package} --silent";
        Restart = "on-failure";
        RestartSec = 5;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
