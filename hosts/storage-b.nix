{ ... }:

{
  imports = [ ./common.nix ../hardware/storage-b.nix ];
  haSan.nodeName = "storage-b";
}
