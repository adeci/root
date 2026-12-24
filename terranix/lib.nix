{
  clan-cli,
  lib,
}:
{
  # Plans show it as "(sensitive value)"; list the secret in clanSecrets.
  clanSecret = secret: "\${sensitive(data.external.${secret}.result.secret)}";

  setClanVar =
    machine: var: "${lib.getExe clan-cli} vars set ${machine} ${var.generator}/${var.file}";

  safeName = builtins.replaceStrings [ "." "-" ":" ] [ "_" "_" "_" ];
}
