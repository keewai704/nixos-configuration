{
  config,
  inputs,
  pkgs,
  ...
}:
{
  _module.args.cudaPkgs = import inputs.nixpkgs {
    inherit (pkgs.stdenv.hostPlatform) system;
    config = {
      allowUnfree = true;
      cudaSupport = true;
    };
  };

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  services.xserver.videoDrivers = [ "nvidia" ];

  environment.sessionVariables.VKD3D_DISABLE_EXTENSIONS = "VK_NV_raw_access_chains";

  hardware.nvidia = {
    modesetting.enable = true;
    open = true;
    package = config.boot.kernelPackages.nvidiaPackages.legacy_580;
  };
}
