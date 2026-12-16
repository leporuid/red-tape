# contrib/hjem.nix — Hjem and Hjem-Rum host + module support with Manifest v3
# https://github.com/feel-co/hjem
# https://github.com/snugnug/hjem-rum
{
  name = "hjem";
  impl =
    { ... }:
    {
      scanHostTypes = [
        {
          type = "hjem";
          file = "hjem-configuration.nix";
        }
        {
          type = "hjem";
          file = "home-configuration.nix";
        }
      ];

      hostTypes.hjem = {
        outputKey = "hjemConfigurations";
        getSystem = v: v.system;
        getCheckTarget = v: v.build;
        build =
          {
            name,
            info,
            specialArgs,
            inputs,
            system,
            pkgsFor,
          }:
          let
            hjem =
              inputs.hjem or (throw "red-tape: hjem contrib needs inputs.hjem (e.g. `github:feel-co/hjem`)");

            systemFile = info.hostPath + "/system.nix";
            hostSystem =
              if builtins.pathExists systemFile then
                let
                  s = import systemFile;
                in
                if builtins.isString s && s != "" then
                  s
                else
                  throw "red-tape: '${toString systemFile}' must evaluate to a non-empty string, got ${builtins.typeOf s}"
              else
                system;
            pkgs = pkgsFor hostSystem;
            lib = inputs.nixpkgs.lib or pkgs.lib;
            isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
            baseHjemSpecialArgs = (import ../lib/internal.nix).mkHjemSpecialArgs {
              inherit inputs;
              system = hostSystem;
            };

            hjem-lib =
              if hjem ? hjem-lib.${hostSystem} then
                hjem.hjem-lib.${hostSystem}
              else if hjem ? hjem-lib.default then
                hjem.hjem-lib.default
              else if hjem ? lib then
                hjem.lib
              else if builtins.pathExists "${hjem}/lib.nix" then
                import "${hjem}/lib.nix" { inherit lib pkgs; }
              else
                throw "red-tape: inputs.hjem does not export a valid hjem-lib or lib.nix";

            utils =
              if builtins.pathExists "${inputs.nixpkgs}/nixos/lib/utils.nix" then
                import "${inputs.nixpkgs}/nixos/lib/utils.nix" {
                  inherit lib pkgs;
                  config = {
                    systemd = {
                      globalEnvironment = { };
                      defaultPath = [ ];
                      enableStrictShellChecks = false;
                    };
                  };
                }
              else if !isDarwin then
                throw "red-tape: hjem contrib requires '${inputs.nixpkgs}/nixos/lib/utils.nix' on non-Darwin platforms"
              else
                { };

            # Platform-specific Hjem core modules + optional ecosystem extensions
            hjemModules = lib.flatten [
              (
                if builtins.pathExists "${hjem}/modules/common/user.nix" then
                  "${hjem}/modules/common/user.nix"
                else
                  throw "red-tape: inputs.hjem is missing required '${hjem}/modules/common/user.nix'"
              )
              (lib.optional (
                !isDarwin && builtins.pathExists "${hjem}/modules/nixos/systemd.nix"
              ) "${hjem}/modules/nixos/systemd.nix")
              (lib.optional (inputs ? hjem-rum) inputs.hjem-rum.hjemModules.default)
              (lib.optional (inputs ? hjem-impure) inputs.hjem-impure.hjemModules.default)
            ];

            evalResult = lib.evalModules {
              class = "hjem";
              modules = lib.flatten [
                hjemModules
                {
                  user = lib.mkDefault name;
                  directory = lib.mkDefault (if isDarwin then "/Users/${name}" else "/home/${name}");
                  clobberFiles = lib.mkDefault true;
                }
                info.configPath
              ];
              specialArgs =
                baseHjemSpecialArgs
                // specialArgs
                // {
                  inherit pkgs hjem-lib;
                  hostName = specialArgs.hostName or name;
                }
                // lib.optionalAttrs (!isDarwin) {
                  inherit utils;
                };
            };

            cfg = evalResult.config;

            # Synthesize Hjem Manifest v3 schema
            rawFiles = [
              (cfg.files or (throw "red-tape: hjem configuration missing 'files' attribute"))
            ]
            ++ lib.optionals (cfg ? xdg) [
              (cfg.xdg.cache.files or (throw "red-tape: hjem configuration missing 'xdg.cache.files' attribute"))
              (cfg.xdg.config.files or (throw "red-tape: hjem configuration missing 'xdg.config.files' attribute")
              )
              (cfg.xdg.data.files or (throw "red-tape: hjem configuration missing 'xdg.data.files' attribute"))
              (cfg.xdg.state.files or (throw "red-tape: hjem configuration missing 'xdg.state.files' attribute"))
            ];

            toManifestFile =
              if hjem-lib ? fileToJson then
                hjem-lib.fileToJson
              else
                throw "red-tape: hjem-lib does not export required fileToJson function";

            activeFiles = map toManifestFile (
              lib.flatten (
                map (
                  set:
                  lib.filter (file: file.enable or true) (
                    lib.mapAttrsToList (
                      name: file:
                      if builtins.isAttrs file then
                        file
                      else
                        throw "red-tape: hjem file entry '${name}' must be an attrset, got ${builtins.typeOf file}"
                    ) set
                  )
                ) rawFiles
              )
            );

            manifest = {
              version = 3;
              files = activeFiles;
            };

            packages = cfg.packages or (throw "red-tape: hjem configuration missing 'packages' attribute");
          in
          {
            inherit manifest packages;
            inherit (evalResult) config options;
            build = pkgs.writeText "build.json" (
              builtins.toJSON {
                inherit manifest packages;
              }
            );
            system = hostSystem;
            module = {
              _file = toString info.configPath;
              imports = [ info.configPath ];
            };
          };
      };

      moduleTypes = {
        hjem = "hjemModules";
        rum = "rumModules";
      };
    };
}
