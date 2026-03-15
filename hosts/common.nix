{ topology, ... }:

{
  imports = [ ../modules/ha-san.nix ];

  haSan = {
    enable = true;
    manageNetworking = true;
    stateVersion = topology.stateVersion;
    secretsDir = topology.secretsDir;
  };
}
