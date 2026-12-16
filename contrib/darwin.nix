# contrib/darwin.nix — nix-darwin host + module support
# https://github.com/LnL7/nix-darwin
{
  name = "darwin";
  impl =
    { ... }:
    {
      scanHostTypes = [
        {
          type = "darwin";
          file = "darwin-configuration.nix";
        }
      ];
      hostTypes.darwin = {
        outputKey = "darwinConfigurations";
        getSystem =
          h:
          h.config.nixpkgs.hostPlatform.system or h.pkgs.stdenv.hostPlatform.system or h.config.nixpkgs.system
            or (throw "red-tape: darwin host missing config.nixpkgs.hostPlatform.system");
        getCheckTarget =
          h:
          h.system or h.config.system.build.toplevel
            or (throw "red-tape: darwin host missing system activation package");
        build =
          {
            name,
            info,
            specialArgs,
            inputs,
            system ? null,
          }:
          let
            nd = inputs.nix-darwin or (throw "red-tape: darwin contrib needs inputs.nix-darwin");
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
          in
          builtins.addErrorContext "while building darwin host '${name}'" (
            builtins.seq hostSystem (
              nd.lib.darwinSystem {
                modules = [
                  info.configPath
                ]
                ++ (
                  if builtins.pathExists systemFile then
                    [
                      {
                        nixpkgs.hostPlatform = hostSystem;
                      }
                    ]
                  else
                    [ ]
                );
                specialArgs = specialArgs // {
                  hostName = name;
                };
              }
            )
          );
      };
      moduleTypes = {
        darwin = "darwinModules";
      };
    };
}
