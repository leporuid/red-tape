{ lib, pkgs }:
{
  fileToJson =
    f:
    lib.filterAttrs (_: v: v != null) {
      clobber = f.clobber or null;
      gid = f.gid or null;
      permissions = f.permissions or null;
      source = f.source or null;
      target = f.target or null;
      type = f.type or "symlink";
      uid = f.uid or null;
    };
}
