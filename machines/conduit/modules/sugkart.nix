# The public side of SugKart's records service on leviathan: Discord login,
# the site and the API the game talks to.
{ lib, self, ... }:
let
  inherit (self.inventory.cloudflare.dns.kart) host;
  # Must match services.sugkart.records.port on leviathan.
  upstream = "http://leviathan.${self.inventory.tailnet.domain}:8480";

  # Requests per client address. Friends can share one, so all of these leave
  # room for a house full of players.
  zones = {
    # Starting a login in the game or launcher.
    pair = "6r/m";
    # Waiting for it: every game asks every 2 seconds.
    pair_poll = "2r/s";
    # The browser's part of a login takes three requests.
    login = "10r/m";
    # An open page fetches itself again on news, up to once a second in a race.
    site = "10r/s";
    # Each page opens one of these when it comes into view.
    events = "2r/s";
    # One page has a picture for every course on it.
    static = "50r/s";
    dist = "50r/s";
    api = "20r/s";
    # A driver sends and every watcher fetches several pieces of a run per second.
    run_data = "60r/s";
  };

  limited =
    {
      zone,
      burst,
      extra ? "",
    }:
    {
      proxyPass = "$sugkart_records";
      extraConfig = ''
        limit_req zone=sugkart_${zone} burst=${toString burst} nodelay;
        ${extra}
      '';
    };

  # Paths and queries here hold login secrets.
  secret = "access_log off;";

  login = limited {
    zone = "login";
    burst = 10;
    extra = secret;
  };

  # A first install is some 500 files, most of them small, over 4 connections.
  download = limited {
    zone = "dist";
    burst = 600;
    extra = ''
      limit_conn sugkart_downloads 16;
      # A slow download waits here, not in a file on this machine's disk.
      proxy_max_temp_file_size 0;
      proxy_read_timeout 1h;
      proxy_send_timeout 1h;
      send_timeout 5m;
    '';
  };
in
{
  services.nginx = {
    commonHttpConfig = ''
      ${lib.concatMapAttrsStringSep "\n" (
        zone: rate: "limit_req_zone $binary_remote_addr zone=sugkart_${zone}:1m rate=${rate};"
      ) zones}
      limit_conn_zone $binary_remote_addr zone=sugkart_clients:1m;
      limit_conn_zone $binary_remote_addr zone=sugkart_downloads:1m;
      limit_conn_zone $binary_remote_addr zone=sugkart_pictures:1m;
    '';

    virtualHosts.${host} = {
      enableACME = true;
      forceSSL = true;
      extraConfig = ''
        # A variable, so nginx can reload while MagicDNS is down.
        resolver 100.100.100.100 valid=30s ipv6=off;
        set $sugkart_records "${upstream}";

        client_max_body_size 64k;
        limit_conn sugkart_clients 60;
        limit_conn_status 429;
        limit_req_status 429;
        # A refused request is logged with its path, which can hold login secrets.
        limit_conn_log_level info;
        limit_req_log_level info;
      '';

      locations = {
        "= /api/v1/pair" = limited {
          zone = "pair";
          burst = 5;
          extra = secret;
        };
        "/api/v1/pair/" = limited {
          zone = "pair_poll";
          burst = 10;
          extra = secret;
        };
        "= /login" = login;
        "= /link" = login;
        "= /auth/discord/callback" = login;

        "/" = limited {
          zone = "site";
          burst = 40;
        };
        # Tells open pages that something changed; there is a sign of life every
        # 20 seconds.
        "= /events" = limited {
          zone = "events";
          burst = 20;
          extra = ''
            proxy_buffering off;
            proxy_read_timeout 1m;
          '';
        };
        "/static/" = limited {
          zone = "static";
          burst = 300;
          # Over HTTP/2 a browser asks for all pictures of a page at once.
          extra = "limit_conn sugkart_pictures 200;";
        };

        "/api/v1/" = limited {
          zone = "api";
          burst = 60;
        };
        # A record with its ghost of up to 4 MiB.
        "= /api/v1/records" = limited {
          zone = "api";
          burst = 60;
          extra = "client_max_body_size 5m;";
        };
        # A time-trial room's driver sends a run as it is driven; after an outage that
        # can be all of it at once, and a run holds up to 8 MiB.
        "~ ^/api/v1/rooms/[^/]+/runs/[^/]+/data$" = limited {
          zone = "run_data";
          burst = 200;
          extra = "client_max_body_size 9m;";
        };

        "/api/v1/dist/blobs/" = download;
        "/download/" = download;
        # The page itself, which nginx would otherwise send to the folder above.
        "= /download" = limited {
          zone = "site";
          burst = 40;
        };
      };
    };
  };
}
