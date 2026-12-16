# contrib/system-manager.nix — system-manager host support
# https://github.com/numtide/system-manager
{
  name = "system-manager";
  impl =
    { ... }:
    {
      scanHostTypes = [
        {
          type = "system-manager";
          file = "system-configuration.nix";
        }
      ];
      hostTypes.system-manager = {
        outputKey = "systemConfigs";
        getSystem =
          h:
          h.config.nixpkgs.hostPlatform.system or h.config.system.build.toplevel.system
            or (throw "red-tape: system-manager host missing hostPlatform.system");
        getCheckTarget =
          h:
          h.config.system.build.toplevel or h.config.build.toplevel
            or (throw "red-tape: system-manager host missing toplevel check target");
        build =
          {
            name,
            info,
            specialArgs,
            inputs,
            system ? null,
          }:
          let
            sm =
              inputs.system-manager or (throw "red-tape: system-manager contrib needs inputs.system-manager");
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
          builtins.addErrorContext "while building system-manager host '${name}'" (
            builtins.seq hostSystem (
              sm.lib.makeSystemConfig {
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
        system = "systemModules";
      };
    };
}
