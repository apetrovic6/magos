# `flake.darwinModules.<name>`: nix-darwin modules, like flake-parts' own
# nixosModules. Declared so several files can each add one (claude-accounts,
# darwin-desktop); undeclared, a second definition is a conflict.
{ lib, flake-parts-lib, ... }:
{
  options.flake = flake-parts-lib.mkSubmoduleOptions {
    darwinModules = lib.mkOption {
      type = lib.types.lazyAttrsOf lib.types.deferredModule;
      default = { };
      description = "nix-darwin modules, by name.";
    };
  };
}
