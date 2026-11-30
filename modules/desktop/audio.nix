{ pkgs, ... }:
let
  easyeffectsPresets = pkgs.runCommand "easyeffects-presets" { } ''
    mkdir -p $out/share/easyeffects/input
    cp ${./presets}/*.json $out/share/easyeffects/input/
  '';
in
{
  environment.systemPackages = [
    pkgs.pavucontrol
    pkgs.pulseaudio
    pkgs.easyeffects
    easyeffectsPresets
  ];

  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;

    wireplumber.extraConfig."50-shure-mv7+" = {
      "monitor.alsa.rules" = [
        {
          matches = [
            { "node.name" = "~alsa_input.*Shure.*MV7.*"; }
          ];
          actions.update-props = {
            "node.volume" = 1.0;
          };
        }
      ];
    };

    wireplumber.extraConfig."50-sennheiser-btd700" = {
      "monitor.alsa.rules" = [
        {
          matches = [
            { "node.name" = "~alsa_input.usb-Sennheiser_BTD_700.*"; }
          ];
          actions.update-props = {
            "node.disabled" = true;
          };
        }
      ];
    };
  };

  environment.pathsToLink = [ "/share/easyeffects" ];
  systemd.user.services.easyeffects = {
    description = "EasyEffects audio processing";
    partOf = [ "graphical-session.target" ];
    after = [
      "graphical-session.target"
      "pipewire.service"
    ];
    requisite = [ "graphical-session.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.easyeffects}/bin/easyeffects --gapplication-service";
      Restart = "on-failure";
      RestartSec = 3;
    };
    wantedBy = [ "graphical-session.target" ];
  };
}
