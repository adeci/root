# SugKart, the friends' SRB2Kart server. Players reach the race lobby through
# conduit's public stream and log in with Discord at the records service, which
# hands them a short-lived ticket; the lobby admits only tickets signed with
# the key the two share.
{
  config,
  lib,
  pkgs,
  self,
  ...
}:
let
  inherit (self.inputs) sugkart;
  inherit (config.clan.core.vars) generators;
  # Players and browsers reach both services through it, and nobody else has to.
  conduit = self.inventory.machines.conduit.tailnet;
in
{
  imports = [ sugkart.nixosModules.default ];

  clan.core.vars.generators = {
    sugkart-ticket-key = {
      files = {
        key.restartUnits = [ "sugkart-records.service" ];
        "lobby.cfg".restartUnits = [ "sugkart-race.service" ];
      };
      runtimeInputs = [ pkgs.openssl ];
      script = ''
        key=$(openssl rand -hex 32)
        printf '%s\n' "$key" > "$out/key"
        printf 'sugkart_ticketkey "%s"\n' "$key" > "$out/lobby.cfg"
      '';
    };

    # The Discord application players log in with, from its developer portal
    # page. It must allow https://<kart host>/auth/discord/callback as a redirect.
    sugkart-discord = {
      prompts = {
        client-id = {
          description = "SugKart Discord application: client ID";
          type = "line";
        };
        client-secret = {
          description = "SugKart Discord application: client secret";
          type = "hidden";
        };
        guild-id = {
          description = "Discord server whose members may play SugKart: server ID";
          type = "line";
        };
        webhook-url = {
          description = "Discord webhook URL that announces new records (empty: no announcements)";
          type = "hidden";
        };
      };
      files = lib.genAttrs [ "records.env" "client-secret" "webhook-url" ] (_: {
        restartUnits = [ "sugkart-records.service" ];
      });
      script = ''
        {
          printf 'SUGKART_RECORDS_DISCORD_CLIENT_ID=%s\n' "$(< "$prompts/client-id")"
          printf 'SUGKART_RECORDS_DISCORD_GUILD_ID=%s\n' "$(< "$prompts/guild-id")"
        } > "$out/records.env"
        cp "$prompts/client-secret" "$out/client-secret"
        cp "$prompts/webhook-url" "$out/webhook-url"
      '';
    };
  };

  services.sugkart = {
    instances.race = sugkart.lobbies.race // {
      # Must match the sugkart-race stream in inventory/ingress.nix.
      port = 5029;
      secretConfigFile = generators.sugkart-ticket-key.files."lobby.cfg".path;
      allowedPeers = [ conduit ];
      # The site shows the race under way and keeps the results.
      reportUrl = "http://127.0.0.1:${toString config.services.sugkart.records.port}";
      settings = sugkart.lobbies.race.settings // {
        # Players arrive through conduit, so NAT hole punching has no use.
        holepunchserver = "";
      };
    };

    # Logins, time-trial records and the leaderboard. conduit serves it to the
    # internet and tells it who is asking.
    records = {
      enable = true;
      listenAddress = "0.0.0.0";
      # Must match the upstream in machines/conduit/modules/sugkart.nix.
      port = 8480;
      allowedPeers = [ conduit ];
      trustedProxies = [ conduit ];
      publicUrl = "https://${self.inventory.cloudflare.dns.kart.host}";
      # What players download is the locked sugkart input's own release. Made by
      # `nix run .#sugkart-publish`, anew for every update of that input.
      distSignature = ./sugkart-release.sig;
      environmentFile = generators.sugkart-discord.files."records.env".path;
      ticketKeyFile = generators.sugkart-ticket-key.files.key.path;
      # The owners (SUGKART_RECORDS_OWNERS) are in the encrypted environment
      # file; they make other admins on the site.
      discord = {
        clientSecretFile = generators.sugkart-discord.files.client-secret.path;
        webhookUrlFile = generators.sugkart-discord.files.webhook-url.path;
      };
    };
  };
}
