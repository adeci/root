# The private forge, for the tailnet and users sequoia is shared with. Its name
# resolves to sequoia's Tailscale IPv6 address alone, where the policy admits
# them and it is the only site. They read a repository without an account only
# once it is made public; nixbot's account reads a private one once it is made
# a collaborator there.
{
  config,
  lib,
  pkgs,
  self,
  ...
}:
let
  inherit (self.inventory.cloudflare.dns.git) host;
  cfg = config.services.forgejo;
  inherit (config.clan.core.vars) generators;
  admin = "adeci";
  socket = cfg.settings.server.HTTP_ADDR;
  # Forgejo's own SSH server: the Tailscale policy keeps shared users off sshd.
  sshPort = 2222;
  tailscaleIpv6 = "fd7a:115c:a1e0::/48";
  database = cfg.database.path;
  backupDir = "/var/backup/forgejo";
  systemctl = lib.getExe' config.systemd.package "systemctl";

  snapshotDatabase = pkgs.writeShellApplication {
    name = "forgejo-snapshot-database";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.sqlite
      pkgs.util-linux
    ];
    text = ''
      install -d -m 0700 -o ${cfg.user} -g ${cfg.group} ${backupDir}
      runuser -u ${cfg.user} -- sqlite3 -cmd ".timeout 30000" ${database} ".backup '${backupDir}/forgejo.db'"
    '';
  };

  # alex's keys as the API takes them; Forgejo stores a key without its comment.
  declaredKeys = pkgs.writeText "forgejo-keys.json" (
    builtins.toJSON (
      map (
        key:
        let
          fields = lib.splitString " " key;
        in
        {
          title = lib.last fields;
          key = lib.concatStringsSep " " (lib.take 2 fields);
        }
      ) self.users.alex.sshKeys
    )
  );

  account = pkgs.writeShellApplication {
    name = "forgejo-account";
    runtimeInputs = [
      cfg.package
      pkgs.coreutils
      pkgs.curl
      pkgs.gnugrep
      pkgs.jq
    ];
    text = ''
      token=${cfg.stateDir}/data/account-token
      url=http://forgejo/api/v1/user/keys

      api() {
        curl --fail --silent --show-error --unix-socket ${socket} --header @"$token" "$@"
      }

      if ! forgejo admin user list --admin | grep --quiet --word-regexp ${admin}; then
        forgejo admin user create --admin --username ${admin} --email ${self.users.alex.git.email} \
          --password "$(< "$CREDENTIALS_DIRECTORY/admin-password")" --must-change-password=false
      fi

      # nixbot's account, kept on the password its machine holds too.
      ci=$(< ${generators.forge-ci.files.username.path})
      if forgejo admin user list | grep --quiet --word-regexp "$ci"; then
        forgejo admin user change-password --username "$ci" \
          --password "$(< "$CREDENTIALS_DIRECTORY/ci-password")" --must-change-password=false
      else
        forgejo admin user create --username "$ci" --email "$ci@${host}" \
          --password "$(< "$CREDENTIALS_DIRECTORY/ci-password")" --must-change-password=false
      fi

      # Forgejo shows a token once, so it stays here, as the header curl sends.
      # A lost file gets a new token: a name can't be used twice.
      if [[ ! -s $token ]]; then
        secret=$(
          forgejo admin user generate-access-token --username ${admin} \
            --token-name "keys-$(date +%s)" --scopes write:user --raw
        )
        (
          umask 077
          printf 'Authorization: token %s\n' "$secret" > "$token"
        )
      fi

      have=$(api "$url?limit=50" | jq 'map({ id, key: (.key | split(" ")[:2] | join(" ")) })')

      jq --compact-output --argjson have "$have" \
        '.[] | select(.key as $key | $have | all(.key != $key))' ${declaredKeys} |
        while read -r key; do
          api --json "$key" "$url" > /dev/null
        done

      jq --slurpfile declared ${declaredKeys} \
        '.[] | select(.key as $key | $declared[0] | all(.key != $key)) | .id' <<< "$have" |
        while read -r id; do
          api --request DELETE "$url/$id"
        done
    '';
  };

  restoreDatabase = pkgs.writeShellApplication {
    name = "forgejo-restore-database";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      # A journal restored beside the live database would be replayed into the snapshot.
      rm -f ${database}-journal ${database}-wal ${database}-shm
      install -m 0640 -o ${cfg.user} -g ${cfg.group} ${backupDir}/forgejo.db ${database}
    '';
  };
in
{
  imports = [ self.modules.nixos.forge-ci ];

  services.forgejo = {
    enable = true;
    settings = {
      DEFAULT.APP_NAME = host;
      server = {
        DOMAIN = host;
        ROOT_URL = "https://${host}/";
        PROTOCOL = "http+unix";
        LANDING_PAGE = "explore";
        START_SSH_SERVER = true;
        SSH_PORT = sshPort;
        BUILTIN_SSH_SERVER_USER = "git";
      };
      service.DISABLE_REGISTRATION = true;
      session.COOKIE_SECURE = true;
      # What the new repository form starts with.
      repository.DEFAULT_PRIVATE = "private";
      actions.ENABLED = false;
    };
  };

  # Registration is off: this creates alex's account, with his keys from
  # inventory/users, and nixbot's. It runs at every start of Forgejo and whenever
  # the keys change, so a key added in the web UI is removed again.
  systemd.services.forgejo-account = {
    description = "Forgejo's accounts and alex's SSH keys";
    after = [ "forgejo.service" ];
    partOf = [ "forgejo.service" ];
    wantedBy = [ "forgejo.service" ];
    # Where Forgejo's command line finds the configuration and the database.
    environment = {
      USER = cfg.user;
      HOME = cfg.stateDir;
      FORGEJO_WORK_DIR = cfg.stateDir;
      FORGEJO_CUSTOM = cfg.customDir;
    };
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      User = cfg.user;
      Group = cfg.group;
      LoadCredential = [
        "admin-password:${generators.forgejo.files.admin-password.path}"
        "ci-password:${generators.forge-ci.files.password.path}"
      ];
      ExecStart = lib.getExe account;
    };
  };

  # alex's first password: clan vars get sequoia forgejo/admin-password
  clan.core.vars.generators.forgejo = {
    files.admin-password = { };
    runtimeInputs = [
      pkgs.coreutils
      pkgs.openssl
    ];
    script = ''
      openssl rand -base64 24 | tr -d '\n' > "$out/admin-password"
    '';
  };

  clan.core.state.forgejo = {
    folders = [
      cfg.stateDir
      backupDir
    ];
    # Restic may read the live database mid-write; a restore takes this copy instead.
    preBackupScript = lib.getExe snapshotDatabase;
    preRestoreScript = ''
      ${systemctl} stop forgejo.service
    '';
    postRestoreScript = ''
      ${lib.getExe restoreDatabase}
      ${systemctl} start forgejo.service
    '';
  };

  services.nginx.virtualHosts.${host} = {
    useACMEHost = "decio.us";
    onlySSL = true;
    listen = [
      {
        addr = "[::]";
        port = 443;
        ssl = true;
      }
    ];
    # The LAN reaches 443 too, over link-local addresses.
    extraConfig = ''
      allow ${tailscaleIpv6};
      deny all;
      client_max_body_size 512m;
    '';
    locations."/".proxyPass = "http://unix:${socket}";
  };

  # Every other site stays on IPv4, which the policy closes to shared users:
  # over IPv6 they reach 443 and must find the forge alone.
  services.nginx.defaultListenAddresses = [ "0.0.0.0" ];
}
