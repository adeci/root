{
  inputs,
  pkgs,
  self,
}:
let
  inherit (pkgs) lib;

  resticClient = (import ../../../clan-services/restic).roles.client;

  # The settings clan hands the role: checked against its interface, with its defaults.
  resticSettings =
    (lib.evalModules {
      modules = [
        resticClient.interface
        {
          # A local folder rather than object storage, so the test needs no network.
          repositoryBase = "/var/lib/restic";
          credentials = {
            generator = "restic-credentials";
            file = "env";
          };
        }
      ];
    }).config;

  testKey = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  # alex's keys, and one whose private half the test holds.
  declaredKeys = self.users.alex.sshKeys ++ [ testKey.snakeOilEd25519PublicKey ];
in
pkgs.testers.runNixOSTest {
  name = "sequoia-forgejo";
  node.specialArgs = {
    inherit inputs;
    self = self // {
      users = self.users // {
        alex = self.users.alex // {
          sshKeys = declaredKeys;
        };
      };
    };
  };

  nodes.sequoia =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [
        ../../../flake/tests/clan-stand-in.nix
        (resticClient.perInstance { settings = resticSettings; }).nixosModule
        ../modules/forgejo.nix
      ];

      # The real file comes from `clan vars set`; a local repository needs no credentials.
      clan.core.vars.generators.restic-credentials.script = ''touch "$out/env"'';

      # The test talks to Forgejo's socket; nginx would need the real wildcard certificate.
      services.nginx.enable = lib.mkForce false;
      # As public DNS resolves it, to an address of sequoia.
      networking.hosts."::1" = [ config.services.forgejo.settings.server.DOMAIN ];
      environment.systemPackages = [ pkgs.git ];
    };

  testScript =
    { nodes, ... }:
    let
      inherit (nodes.sequoia.clan.core) backups state vars;
      inherit (nodes.sequoia.services) forgejo;
    in
    ''
      socket = "${forgejo.settings.server.HTTP_ADDR}"
      ssh_port = ${toString forgejo.settings.server.SSH_PORT}
      declared_keys = ${toString (builtins.length declaredKeys)}
      private_key = "${testKey.snakeOilEd25519PrivateKey}"
      password_file = "${vars.generators.forgejo.files.admin-password.path}"
      ci_username_file = "${vars.generators.forge-ci.files.username.path}"
      ci_password_file = "${vars.generators.forge-ci.files.password.path}"
      folders = ${builtins.toJSON state.forgejo.folders}
      timer = "restic-backups-${resticSettings.jobName}.timer"
      list_backups = "${backups.providers.restic.list}"
      pre_restore = "${state.forgejo.preRestoreCommand}"
      restore = "${backups.providers.restic.restore}"
      post_restore = "${state.forgejo.postRestoreCommand}"
    ''
    + builtins.readFile ./forgejo.py;
}
