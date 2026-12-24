# nixbot's login on the forge, for flake inputs that are private there. The
# projects it builds live on GitHub, so it has no forge credentials of its own
# to offer: git gets the login as a credential helper, through the GIT_CONFIG_*
# variables nixbot passes to the fetch of a build's inputs, and asks for it only
# once the forge refuses an anonymous read.
#
# Every project's builds can use it, pull requests included. The account must
# be a collaborator only on repositories all of them may read.
{
  config,
  pkgs,
  self,
  ...
}:
let
  inherit (self.inventory.cloudflare.dns.git) host;
  login = config.clan.core.vars.generators.forge-ci.files;

  # The fetch runs with a scrubbed environment: no $CREDENTIALS_DIRECTORY.
  credential = pkgs.writeShellScript "forge-credential" ''
    if [[ $1 == get ]]; then
      printf 'username=%s\npassword=%s\n' \
        "$(< ${login.username.path})" "$(< /run/credentials/nixbot.service/forge-password)"
    fi
  '';
in
{
  imports = [ self.modules.nixos.forge-ci ];

  systemd.services.nixbot = {
    environment = {
      GIT_CONFIG_COUNT = "1";
      GIT_CONFIG_KEY_0 = "credential.https://${host}.helper";
      GIT_CONFIG_VALUE_0 = "${credential}";
    };
    serviceConfig.LoadCredential = [ "forge-password:${login.password.path}" ];
  };
}
