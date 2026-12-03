# Super Monkey Ball in the browser, for the tailnet and the users leviathan is
# shared with. Browsers refuse the game's shared memory on plain http, and
# shared users only reach leviathan by its MagicDNS name, so Tailscale serves
# it over HTTPS under that name; smb.adeci.dev redirects there.
{
  config,
  lib,
  pkgs,
  self,
  ...
}:
let
  host = "${config.networking.hostName}.${self.inventory.tailnet.domain}";
  sharedPort = 8443;
  backendPort = 8490;
  tailscale = lib.getExe config.services.tailscale.package;
  # Holds the two disc images, copied in by hand and world-readable: the
  # service runs as a DynamicUser. Never in the store.
  gameData = "/var/lib/korokoro-gamedata";
in
{
  imports = [ self.inputs.korokoro.nixosModules.default ];

  systemd.tmpfiles.rules = [ "d ${gameData} 0755 root root -" ];

  services.korokoro = {
    enable = true;
    listenAddress = "127.0.0.1";
    httpPort = backendPort;
    relayPort = backendPort;
    assetMode = "http-gamedata";
    gameDataDir = gameData;
    publicHost = host;
    # The page's own origin, spelled out for its WebSocket.
    cspConnectSrc = [ "wss://${host}:${toString sharedPort}" ];
    trustedProxies = [ "127.0.0.1" ];
  };

  systemd.services.korokoro-tailscale-serve = {
    description = "Expose korokoro on Tailscale port ${toString sharedPort}";
    after = [
      "network-online.target"
      "tailscaled.service"
      "tailscaled-autoconnect.service"
      "korokoro.service"
    ];
    wants = [
      "network-online.target"
      "tailscaled.service"
      "korokoro.service"
    ];
    wantedBy = [
      "multi-user.target"
      "tailscaled.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = lib.getExe (
        pkgs.writeShellApplication {
          name = "korokoro-tailscale-serve-start";
          runtimeInputs = [
            pkgs.coreutils
            config.services.tailscale.package
          ];
          text = ''
            for _ in $(seq 1 30); do
              if tailscale status --peers=false >/dev/null 2>&1; then
                break
              fi
              sleep 1
            done
            exec tailscale serve --yes --bg --https=${toString sharedPort} http://127.0.0.1:${toString backendPort}
          '';
        }
      );
      ExecStop = "-${tailscale} serve --https=${toString sharedPort} off";
    };
  };
}
