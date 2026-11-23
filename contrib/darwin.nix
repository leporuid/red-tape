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
          h.config.nixpkgs.hostPlatform.system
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
          }:
          let
            nd = inputs.nix-darwin or (throw "red-tape: darwin contrib needs inputs.nix-darwin");
          in
          builtins.addErrorContext "while building darwin host '${name}'" (
            nd.lib.darwinSystem {
              modules = [ info.configPath ];
              specialArgs = specialArgs // {
                hostName = name;
              };
            }
          );
      };
      moduleTypes = {
        darwin = "darwinModules";
      };
    };
}
