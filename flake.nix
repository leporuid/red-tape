{
  description = "red-tape — convention-based project builder on adios-flake";

  inputs = {
    adios-flake.url = "github:Mic92/adios-flake";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { adios-flake, nixpkgs, ... }:
    let
      redTape = import ./lib { inherit adios-flake; };
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
        "x86_64-darwin"
      ];
      eachSystem =
        f:
        builtins.foldl' (
          acc: system:
          acc
          // {
            ${system} = f (import nixpkgs { inherit system; });
          }
        ) { } systems;
    in
    {
      inherit (redTape) modules;

      lib = {
        inherit (redTape) mkPerSystem mkHjemSpecialArgs;
      };

      mkFlake =
        args:
        redTape.mkFlake (
          args
          // {
            systems = args.systems or systems;
          }
        );

      formatter = eachSystem (pkgs: pkgs.nixfmt-tree);

      hjemSchemas = {
        hjemConfigurations = {
          version = 1;
          doc = "The `hjemConfigurations` flake output defines standalone Hjem configurations with Manifest v3.";
          inventory = output: {
            children = builtins.mapAttrs (_: cfg: {
              what = "Hjem configuration";
              derivationAttrPath = [ "build" ];
              forSystems =
                if cfg ? system && builtins.isString cfg.system && cfg.system != "" then
                  [ cfg.system ]
                else
                  throw "red-tape: hjemConfiguration missing required 'system' attribute";
              evalChecks = {
                hasManifest =
                  let
                    allowedTypes = [
                      "symlink"
                      "copy"
                      "delete"
                      "directory"
                      "modify"
                    ];
                    files = cfg.manifest.files or null;
                    isValidEntry =
                      f:
                      let
                        validType =
                          builtins.isAttrs f && (f ? type) && builtins.isString f.type && builtins.elem f.type allowedTypes;
                        validTarget = builtins.isAttrs f && (f ? target) && builtins.isString f.target && f.target != "";
                        needsSource = validType && (f.type == "symlink" || f.type == "copy");
                        validSource =
                          !needsSource
                          || (
                            (f ? source)
                            && (
                              (builtins.isString f.source && f.source != "")
                              || builtins.isPath f.source
                              || (builtins.isAttrs f.source && f.source ? outPath)
                            )
                          );
                      in
                      validType && validTarget && validSource;
                    noDuplicateTargets =
                      let
                        targets = builtins.map (f: f.target) files;
                        uniqueTargets = builtins.attrNames (
                          builtins.listToAttrs (
                            builtins.map (t: {
                              name = t;
                              value = true;
                            }) targets
                          )
                        );
                      in
                      builtins.length targets == builtins.length uniqueTargets;
                  in
                  (cfg ? manifest)
                  && builtins.isAttrs cfg.manifest
                  && (cfg.manifest.version or null) == 3
                  && builtins.isList files
                  && builtins.all isValidEntry files
                  && noDuplicateTargets;
                hasValidSystem = cfg ? system && builtins.isString cfg.system && cfg.system != "";
              };
            }) output;
          };
        };

        hjemModules = {
          version = 1;
          doc = "The `hjemModules` flake output defines importable Hjem modules.";
          inventory = output: {
            children = builtins.mapAttrs (name: _: {
              what = "Hjem module";
              evalChecks.isValid =
                let
                  raw = output.${name};
                  mod = if builtins.isPath raw then import raw else raw;
                in
                builtins.isAttrs mod || builtins.isFunction mod;
            }) output;
          };
        };

        rumModules = {
          version = 1;
          doc = "The `rumModules` flake output defines importable Hjem-Rum modules.";
          inventory = output: {
            children = builtins.mapAttrs (name: _: {
              what = "Hjem-Rum module";
              evalChecks.isValid =
                let
                  raw = output.${name};
                  mod = if builtins.isPath raw then import raw else raw;
                in
                builtins.isAttrs mod || builtins.isFunction mod;
            }) output;
          };
        };
      };

      devShells = eachSystem (pkgs: {
        default = pkgs.mkShell {
          packages = [
            pkgs.nix-unit
            pkgs.nixfmt-tree
          ];
        };
      });
    };
}
