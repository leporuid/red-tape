# Tests for scanDir
let
  discover = import ../lib/internal.nix;
  inherit (discover) scanDir;
  fixtures = ../tests/fixtures;
  full = fixtures + "/full";
in
{
  testPackages = {
    expr = builtins.attrNames (scanDir (full + "/packages"));
    expected = [
      "goodbye"
      "hello"
    ];
  };

  testFileType = {
    expr = (scanDir (full + "/packages")).hello.type;
    expected = "file";
  };

  testDirType = {
    expr = (scanDir (full + "/packages")).goodbye.type;
    expected = "directory";
  };

  testDevshells = {
    expr = builtins.attrNames (scanDir (full + "/devshells"));
    expected = [ "backend" ];
  };

  testNonExistent = {
    expr = scanDir (full + "/nonexistent");
    expected = { };
  };

  testEmpty = {
    expr = scanDir (fixtures + "/empty");
    expected = { };
  };

  testChecks = {
    expr = builtins.attrNames (scanDir (full + "/checks"));
    expected = [ "mycheck" ];
  };

  testSymlinks = {
    expr =
      let
        res = scanDir (fixtures + "/symlinks");
      in
      {
        names = builtins.sort builtins.lessThan (builtins.attrNames res);
        fileType = res.linked-file.type;
        dirType = res.linked-dir.type;
      };
    expected = {
      names = [
        "linked-dir"
        "linked-file"
      ];
      fileType = "file";
      dirType = "directory";
    };
  };
}
