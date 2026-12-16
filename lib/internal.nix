# Internal scanning and builder primitives used by red-tape modules
let
  inherit (builtins)
    addErrorContext
    attrNames
    concatStringsSep
    elem
    filter
    foldl'
    functionArgs
    head
    intersectAttrs
    isAttrs
    length
    listToAttrs
    map
    mapAttrs
    match
    pathExists
    readDir
    ;

  # ── Scanning primitives ────────────────────────────────────────────

  # Scan a directory for .nix files and subdirectories with default.nix.
  # Returns { name = { path; type = "file"|"directory"; }; ... }
  # .nix files take precedence over directories with the same stem.
  scanDir =
    path:
    if !pathExists path then
      { }
    else
      let
        entries = readDir path;
        dirs = listToAttrs (
          filter (x: x != null) (
            map (
              name:
              if
                (entries.${name} == "directory" || entries.${name} == "symlink")
                && pathExists (path + "/${name}/default.nix")
              then
                {
                  inherit name;
                  value = {
                    path = path + "/${name}";
                    type = "directory";
                  };
                }
              else
                null
            ) (attrNames entries)
          )
        );
        files = listToAttrs (
          filter (x: x != null) (
            map (
              name:
              let
                m = match "(.+)\\.nix$" name;
              in
              if
                (
                  entries.${name} == "regular"
                  || (entries.${name} == "symlink" && !pathExists (path + "/${name}/default.nix"))
                )
                && m != null
                && name != "default.nix"
              then
                {
                  name = head m;
                  value = {
                    path = path + "/${name}";
                    type = "file";
                  };
                }
              else
                null
            ) (attrNames entries)
          )
        );
      in
      dirs // files;

  # Like scanDir but for hosts: walks subdirs looking for sentinel files
  # (e.g. configuration.nix) to determine host type.
  # Returns { name = { type; configPath; hostPath; }; ... }.
  scanHosts =
    path: hostTypes:
    if !pathExists path then
      { }
    else
      let
        entries = readDir path;
      in
      listToAttrs (
        filter (x: x != null) (
          map (
            name:
            if entries.${name} != "directory" then
              null
            else
              let
                hostPath = path + "/${name}";
                hits = filter (t: pathExists (hostPath + "/${t.file}")) hostTypes;
              in
              if hits == [ ] then
                null
              else if length hits > 1 then
                let
                  desc = map (t: "${t.type} (${t.file})") hits;
                in
                throw "red-tape: ambiguous host type for '${name}' at '${hostPath}': matches multiple sentinels [${concatStringsSep ", " desc}]"
              else
                {
                  inherit name;
                  value = {
                    type = (head hits).type;
                    configPath = hostPath + "/${(head hits).file}";
                    inherit hostPath;
                  };
                }
          ) (attrNames entries)
        )
      );

  # Scan subdirectories of a path, applying f to each.
  # Returns { name = f (path + "/${name}"); ... } or {} if path is missing.
  scanSubdirs =
    path: f:
    if !pathExists path then
      { }
    else
      let
        entries = readDir path;
      in
      listToAttrs (
        map (name: {
          inherit name;
          value = f (path + "/${name}");
        }) (filter (name: entries.${name} == "directory") (attrNames entries))
      );

  # Scan a directory for entries, with optional single-file fallback.
  #   scanEntries { dir = src + "/packages"; single = src + "/package.nix"; }
  scanEntries =
    {
      dir ? null,
      single ? null,
      singleName ? "default",
    }:
    let
      optionalDefault =
        path:
        if pathExists (path + "/default.nix") then
          {
            default = {
              path = path + "/default.nix";
              type = "file";
            };
          }
        else
          { };
      optionalSingle =
        path: name:
        if pathExists path then
          {
            ${name} = {
              inherit path;
              type = "file";
            };
          }
        else
          { };
    in
    (if dir != null then optionalDefault dir // scanDir dir else { })
    // (if single != null then optionalSingle single singleName else { });

  # ── Builder helpers ────────────────────────────────────────────────

  entryPath = e: if e.type == "directory" then e.path + "/default.nix" else e.path;

  callFile =
    scope: path: extra:
    addErrorContext "while evaluating '${toString path}'" (
      let
        fn = import path;
      in
      fn (intersectAttrs (functionArgs fn) (scope // extra))
    );

  buildAll = scope: mapAttrs (pname: e: callFile scope (entryPath e) { inherit pname; });

  filterPlatforms =
    system: a:
    listToAttrs (
      filter (x: x != null) (
        map (
          n:
          let
            pkg = a.${n};
            platforms = pkg.meta.platforms or null;
            badPlatforms = pkg.meta.badPlatforms or [ ];
            broken = pkg.meta.broken or false;
          in
          if broken || elem system badPlatforms then
            null
          else if platforms != null then
            if elem system platforms then
              {
                name = n;
                value = pkg;
              }
            else
              null
          else
            {
              name = n;
              value = pkg;
            }
        ) (attrNames a)
      )
    );

  withPrefix =
    pre: a:
    listToAttrs (
      map (n: {
        name = "${pre}${n}";
        value = a.${n};
      }) (attrNames a)
    );

  mkPerSystem =
    {
      inputs,
      system,
      ...
    }:
    mapAttrs (
      _: i: if isAttrs i then (i.legacyPackages.${system} or { }) // (i.packages.${system} or { }) else i
    ) inputs;

  mkHjemSpecialArgs =
    {
      inputs,
      system,
      ...
    }:
    {
      inherit inputs;
      flake = inputs.self or null;
      perSystem = mkPerSystem { inherit inputs system; };
    };

  # ── Host builders ──────────────────────────────────────────────────

  # Host type sentinels — checked in order, first match wins.
  coreHostTypes = [
    {
      type = "custom";
      file = "default.nix";
    }
    {
      type = "nixos";
      file = "configuration.nix";
    }
  ];

  defaultHostTypes = {
    custom = {
      outputKey = "nixosConfigurations";
      build =
        {
          name,
          info,
          specialArgs,
          inputs,
        }:
        import info.configPath {
          inherit (specialArgs) flake inputs;
          hostName = name;
        };
    };
    nixos = {
      outputKey = "nixosConfigurations";
      getSystem =
        h:
        h.config.nixpkgs.hostPlatform.system
          or (throw "red-tape: nixos host missing config.nixpkgs.hostPlatform.system");
      getCheckTarget =
        h:
        h.config.system.build.toplevel
          or (throw "red-tape: nixos host missing config.system.build.toplevel");
      build =
        {
          name,
          info,
          specialArgs,
          inputs,
        }:
        builtins.addErrorContext "while building nixos host '${name}'" (
          inputs.nixpkgs.lib.nixosSystem {
            modules = [ info.configPath ];
            specialArgs = specialArgs // {
              hostName = name;
            };
          }
        );
    };
  };

  buildHosts =
    {
      discovered,
      inputs,
      self,
      defaultSystem,
      pkgsFor,
      extraHostTypes ? { },
    }:
    let
      specialArgs = {
        flake = self;
        inherit inputs;
      };
      hostTypes = defaultHostTypes // extraHostTypes;

      loadHost =
        name: info:
        addErrorContext "while building host '${name}' (${info.type})" (
          let
            builder = hostTypes.${info.type} or null;
          in
          if builder == null then
            throw "red-tape: unknown host type '${info.type}' for '${name}'"
          else
            {
              type = info.type;
              outputKey = builder.outputKey;
              value = builder.build (
                intersectAttrs (functionArgs builder.build) {
                  inherit
                    name
                    info
                    specialArgs
                    inputs
                    pkgsFor
                    ;
                  system = defaultSystem;
                }
              );
            }
        );

      loaded = mapAttrs loadHost discovered;

      byOutputKey = foldl' (
        acc: n:
        let
          h = loaded.${n};
          key = h.outputKey;
        in
        acc
        // {
          ${key} = (acc.${key} or { }) // {
            ${n} = h.value;
          };
        }
      ) { } (attrNames loaded);

      autoChecks =
        system:
        listToAttrs (
          filter (x: x != null) (
            map (
              n:
              let
                h = loaded.${n};
                builder = hostTypes.${h.type};
                getSystem =
                  builder.getSystem or (
                    v:
                    v.config.nixpkgs.hostPlatform.system or (throw "red-tape: host type '${h.type}' missing getSystem")
                  );
                getCheckTarget =
                  builder.getCheckTarget or (
                    v:
                    v.config.system.build.toplevel or (throw "red-tape: host type '${h.type}' missing getCheckTarget")
                  );
                s = getSystem h.value;
                target = if s == system then getCheckTarget h.value else null;
              in
              if target != null then
                {
                  name = "${h.type}-${n}";
                  value = target;
                }
              else
                null
            ) (attrNames loaded)
          )
        );
    in
    byOutputKey // { inherit autoChecks; };
in
{
  inherit
    scanDir
    scanHosts
    scanSubdirs
    scanEntries
    entryPath
    callFile
    buildAll
    filterPlatforms
    mkPerSystem
    mkHjemSpecialArgs
    withPrefix
    coreHostTypes
    defaultHostTypes
    buildHosts
    ;
}
