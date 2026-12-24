{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    nix-darwin.url = "github:nix-darwin/nix-darwin";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";

    systems.url = "github:nix-systems/default/future-26.11";

    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";

    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    nixos-hardware.inputs.nixpkgs.follows = "nixpkgs";

    clan-core.url = "https://git.clan.lol/clan/clan-core/archive/main.tar.gz";
    clan-core.inputs.nixpkgs.follows = "nixpkgs";
    clan-core.inputs.flake-parts.follows = "flake-parts";
    clan-core.inputs.nix-darwin.follows = "nix-darwin";
    clan-core.inputs.systems.follows = "systems";
    clan-core.inputs.treefmt-nix.follows = "treefmt-nix";
    clan-core.inputs.sops-nix.follows = "sops-nix";

    sops-nix.url = "github:adeci/sops-nix/restart-after-link";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";

    terranix.url = "github:terranix/terranix";
    terranix.inputs.flake-parts.follows = "flake-parts";
    terranix.inputs.nixpkgs.follows = "nixpkgs";
    terranix.inputs.systems.follows = "systems";

    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";

    microvm.url = "github:microvm-nix/microvm.nix";
    microvm.inputs.nixpkgs.follows = "nixpkgs";

    jovian.url = "github:Jovian-Experiments/Jovian-NixOS";
    jovian.inputs.nixpkgs.follows = "nixpkgs";

    nix-index-database.url = "github:nix-community/nix-index-database";
    nix-index-database.inputs.nixpkgs.follows = "nixpkgs";

    nixbot.url = "github:Mic92/nixbot";
    nixbot.inputs.nixpkgs.follows = "nixpkgs";
    nixbot.inputs.treefmt-nix.follows = "treefmt-nix";

    harmonia.url = "github:nix-community/harmonia";
    harmonia.inputs.nixpkgs.follows = "nixpkgs";
    harmonia.inputs.nix-darwin.follows = "nix-darwin";

    potluck.url = "github:fzakaria/potluck";
    potluck.inputs.nixpkgs.follows = "nixpkgs";

    # Not following nixpkgs, upstream only tests and caches against its own pin
    llm-agents.url = "github:numtide/llm-agents.nix";
    llm-agents.inputs.flake-parts.follows = "flake-parts";
    llm-agents.inputs.systems.follows = "systems";

    # Source only: leviathan builds it with upstream's own package, ahead of nixpkgs' release.
    llama-cpp.url = "github:ggml-org/llama.cpp";
    llama-cpp.flake = false;

    wrapper-modules.url = "github:BirdeeHub/nix-wrapper-modules";
    wrapper-modules.inputs.nixpkgs.follows = "nixpkgs";

    lanzaboote.url = "github:nix-community/lanzaboote/v1.2.0";
    lanzaboote.inputs.nixpkgs.follows = "nixpkgs";

    bootvine.url = "git+https://codeberg.org/wvhulle/bootvine";
    bootvine.inputs.nixpkgs.follows = "nixpkgs";

    emacs-overlay.url = "github:nix-community/emacs-overlay";
    emacs-overlay.inputs.nixpkgs.follows = "nixpkgs";
    emacs-overlay.inputs.nixpkgs-stable.follows = "nixpkgs";

    sdwire-cli.url = "github:Badger-Embedded/sdwire-cli";
    sdwire-cli.flake = false;

    moonshine.url = "github:hgaiser/moonshine/f184d5e3693e09c3a6ab1025bde6cdb67f36a6bc";
    moonshine.inputs.nixpkgs.follows = "nixpkgs";

    pelican.url = "github:adeci/vencord-pelican";
    pelican.inputs.nixpkgs.follows = "nixpkgs";

    mandate.url = "github:adeci/mandate/next";
    mandate.inputs.nixpkgs.follows = "nixpkgs";
    mandate.inputs.treefmt-nix.follows = "treefmt-nix";

    earwig.url = "github:adeci/earwig";
    earwig.inputs.treefmt-nix.follows = "treefmt-nix";
    earwig.inputs.nixbot.follows = "nixbot";

    raidho.url = "git+ssh://git@github.com/adeci/raidho";
    raidho.inputs.nixpkgs.follows = "nixpkgs";

    korokoro.url = "git+ssh://git@github.com/adeci/korokoro";

    sugkart.url = "git+ssh://git@github.com/adeci/sugkart";

    underclass.url = "github:brittonr/underclass";
    underclass.inputs.nixpkgs.follows = "nixpkgs";
    underclass.inputs.systems.follows = "systems";
    underclass.inputs.devenv.follows = "";
  };

  outputs =
    inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [ ./flake ];
      debug = builtins ? currentSystem; # debug mode in repl
      systems = import inputs.systems;
    };
}
