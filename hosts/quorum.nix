{ ... }:

{
  imports = [ ./common.nix ../hardware/quorum.nix ];
  haSan.nodeName = "quorum";
}
