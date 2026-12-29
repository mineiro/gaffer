{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.gaffer;
in
{
  options.services.gaffer = {
    enable = lib.mkEnableOption "gaffer, the Elgato Key Light daemon";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.gaffer;
      defaultText = lib.literalExpression "pkgs.gaffer";
      description = "The gaffer package to use.";
    };

    autoStart = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Start the systemd user service at login to give discovery a head start.
        Otherwise, you can start the service with systemctl or D-Bus activation.
        Gaffer clients can also launch a standalone daemon when the socket is
        unavailable. The first command after a cold start can report no lights
        while discovery is still running.
      '';
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Allow inbound mDNS (UDP 5353), without which discovery finds nothing on
        most default NixOS firewall configurations.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];

    # Picks up lib/systemd/user/gaffer.service from the package.
    systemd.packages = [ cfg.package ];

    # Picks up share/dbus-1/services/io.mineiro.gaffer.service, which is what
    # makes the daemon start on demand.
    services.dbus.packages = [ cfg.package ];

    systemd.user.services.gaffer = lib.mkIf cfg.autoStart {
      wantedBy = [ "default.target" ];
    };

    networking.firewall.allowedUDPPorts = lib.mkIf cfg.openFirewall [ 5353 ];
  };
}
