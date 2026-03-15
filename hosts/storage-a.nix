{ ... }:

{
  imports = [ ./common.nix ../hardware/storage-a.nix ];
  haSan.nodeName = "storage-a";
}
