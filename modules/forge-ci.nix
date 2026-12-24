# The login of nixbot's account on the forge. The forge's machine sets it on the
# account and nixbot's machine hands it to git: one shared generator, so both
# read the same files.
{
  nixos =
    { pkgs, ... }:
    {
      clan.core.vars.generators.forge-ci = {
        share = true;
        files = {
          username.secret = false;
          password = { };
        };
        runtimeInputs = [ pkgs.openssl ];
        script = ''
          echo -n nixbot > "$out/username"
          openssl rand -hex 32 | tr -d '\n' > "$out/password"
        '';
      };
    };
}
