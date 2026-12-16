# contrib/home-manager.nix — home-manager host + module support
# https://github.com/nix-community/home-manager
{
  name = "home-manager";
  impl =
    { ... }:
    {
      scanHostTypes = [
        {
          type = "home-manager";
          file = "home-configuration.nix";
        }
      ];
      hostTypes.home-manager = {
        outputKey = "homeConfigurations";
        getSystem =
          h:
          h.pkgs.stdenv.hostPlatform.system or h.pkgs.system
            or (throw "red-tape: home-manager host missing pkgs.stdenv.hostPlatform.system");
        getCheckTarget =
          h:
          h.activationPackage or h.config.home.activationPackage
            or (throw "red-tape: home-manager host missing activationPackage");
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
            hm = inputs.home-manager or (throw "red-tape: home-manager contrib needs inputs.home-manager");
            # home-manager can't infer the platform like nixosSystem; pass concrete pkgs.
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
          builtins.addErrorContext "while building home-manager host '${name}'" (
            builtins.seq hostSystem (
              hm.lib.homeManagerConfiguration {
                pkgs = pkgsFor hostSystem;
                modules = [ info.configPath ];
                extraSpecialArgs = specialArgs // {
                  hostName = name;
                };
              }
            )
          );
      };
      moduleTypes = {
        home = "homeModules";
      };
    };
}
