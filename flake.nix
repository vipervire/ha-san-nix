{
  description = "NixOS flake for the HA ZFS-over-iSCSI SAN converted from Ansible";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";
  };

  outputs = { self, nixpkgs, ... }:
    let
      system = "x86_64-linux";
      lib = nixpkgs.lib;
      topology = import ./topology.nix;
      mkHost = hostModule: lib.nixosSystem {
        inherit system;
        specialArgs = { inherit topology; };
        modules = [ hostModule ];
      };
    in {
      nixosModules.ha-san = import ./modules/ha-san.nix;

      nixosConfigurations = {
        storage-a = mkHost ./hosts/storage-a.nix;
        storage-b = mkHost ./hosts/storage-b.nix;
        quorum = mkHost ./hosts/quorum.nix;
      };
    };
}
