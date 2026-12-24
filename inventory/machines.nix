# The clan machines and the tailnet.
{
  tailnet = {
    domain = "cymric-daggertooth.ts.net";
    deviceTags = {
      # Runs nixbot, whose evaluations fetch flake inputs from the forge.
      leviathan = [ "tag:ci" ];
      delphi = [ "tag:work" ];
      malum = [ "tag:work" ];
    };
  };

  machines = {
    aegis = {
      tags = [
        "adeci-net"
        "wifi-preload"
        "portable"
      ];
      tailnet = "100.121.2.13";
    };

    atropos = {
      tags = [ "adeci-net" ];
      tailnet = "100.94.70.105";
    };

    bramble = {
      tags = [ "adeci-net" ];
      tailnet = "100.74.133.117";
    };

    chrysalis = {
      tags = [
        "adeci-net-ephemeral"
        "wifi-preload"
      ];
    };

    clotho = {
      tags = [ "adeci-net" ];
      tailnet = "100.87.22.3";
    };

    conduit = {
      tags = [ "adeci-net" ];
      tailnet = "100.115.94.1";
    };

    daedalus = {
      class = "darwin";
      tags = [ "adeci-net" ];
      tailnet = "100.68.244.29";
    };

    icarus = {
      class = "darwin";
      tags = [
        "adeci-net"
        "portable"
      ];
      tailnet = "100.86.7.91";
    };

    janus = {
      tags = [ "adeci-net" ];
      tailnet = "100.65.60.15";
    };

    kasha = {
      tags = [
        "adeci-net"
        "portable"
      ];
      tailnet = "100.70.179.117";
    };

    lachesis = {
      tags = [ "adeci-net" ];
      tailnet = "100.65.112.40";
    };

    leviathan = {
      tags = [ "adeci-net" ];
      tailnet = "100.90.108.13";
    };

    modus = {
      tags = [
        "adeci-net"
        "wifi-preload"
        "portable"
      ];
      tailnet = "100.104.206.85";
    };

    praxis = {
      tags = [
        "adeci-net"
        "wifi-preload"
        "portable"
      ];
      tailnet = "100.88.20.8";
    };

    proteus = {
      tags = [
        "adeci-net"
        "wifi-preload"
        "portable"
      ];
      tailnet = "100.78.27.92";
    };

    sequoia = {
      tags = [ "adeci-net" ];
      tailnet = "100.116.83.84";
    };
  };
}
