{ lib, pkgs }:
{
  fileToJson =
    f:
    lib.filterAttrs (_: v: v != null) {
      clobber = f.clobber or null;
      gid = f.gid or null;
      permissions = f.permissions or null;
      source =
        if (f.source or null) != null then
          f.source
        else if (f.text or null) != null then
          "/nix/store/00000000000000000000000000000000-mock-text"
        else
          null;
      target = f.target or null;
      type = f.type or "symlink";
      uid = f.uid or null;
    };
}
