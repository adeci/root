# Signs the SugKart release of the locked sugkart input, for leviathan to hand
# out to players. To publish a release, from this repository:
#
#   nix flake update sugkart
#   nix run .#sugkart-publish
#   git commit -m "flake: update sugkart" flake.lock machines/leviathan/modules/sugkart-release.sig
#   clan machines update leviathan
#
# It builds the release and signs it with the key git signs commits with, which
# has to be one of the keys built into the launcher. Any commit of the input is
# a release of its own, so an update without this step fails leviathan's build.
{
  inputs,
  stdenv,
  writeShellApplication,
}:
let
  inherit (inputs.sugkart.packages.${stdenv.hostPlatform.system}) sign-release;
in
writeShellApplication {
  name = "sugkart-publish";
  # Where the game is built.
  meta.platforms = [ "x86_64-linux" ];
  runtimeInputs = [ sign-release ];
  text = ''
    root=$(git rev-parse --show-toplevel)
    signature=machines/leviathan/modules/sugkart-release.sig
    if [ ! -e "$root/''${signature%/*}/sugkart.nix" ]; then
      echo "Run this inside the fleet repository." >&2
      exit 1
    fi
    sign-release "$root/$signature"
    # Flakes do not see files git has never heard of.
    git -C "$root" add --intent-to-add "$signature"
    echo "Commit it together with flake.lock, then update leviathan."
  '';
}
