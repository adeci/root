{
  config,
  inputs,
  self,
  ...
}:
let
  services = import ../clan-services { inherit inputs; };
  inherit (config.flake.inventory) tailnet;

  mkInventory =
    {
      domain,
      machines,
      instances,
    }:
    {
      inherit instances;
      machines = builtins.mapAttrs (name: machine: {
        inherit (machine) tags;
        machineClass = machine.class or "nixos";
        deploy.targetHost = "root@${name}.${domain}";
      }) machines;
    };
in
{
  imports = [ inputs.clan-core.flakeModules.default ];

  perSystem =
    { pkgs, system, ... }:
    {
      _module.args.pkgs = import inputs.nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
      clan.pkgs = pkgs;
    };

  flake.clanServices = services;
  flake.lib.mkInventory = mkInventory;

  clan = {
    meta.name = "adeci";
    meta.domain = tailnet.domain;
    inventory = mkInventory {
      inherit (tailnet) domain;
      inherit (config.flake.inventory) machines;
      instances = config.flake.inventory.clanInstances;
    };
    modules = services;
    # Admin keys live on a YubiKey and in the laptops' TPMs: sops needs their plugins.
    secrets.age.plugins = [
      "age-plugin-yubikey"
      "age-plugin-tpm"
    ];
    specialArgs = { inherit self inputs; };
  };
}
