# nixGL application wrapping engine and DSL.
#
# This library provides the infrastructure for wrapping Nix-packaged GUI
# applications with nixGL on a non-NixOS host (Fedora KDE Wayland + NVIDIA).
# Individual applications are declared in ../apps/ and assembled by
# ../apps/default.nix, which calls `buildCatalog` to produce the final output.
{
  config,
  pkgs,
  nixGLBin,
  fcitxEnv,
}:

let
  system = pkgs.stdenv.hostPlatform.system;

  compatibilityScope = "fedora-kde-wayland";
  defaultWorkingDirectory = (import ./desktop-defaults.nix { inherit config; }).workingDirectory;

  normalizeCompatibilityMeta =
    name: compatibility:
    let
      allowedHealthStates = [
        "unknown"
        "healthy"
        "affected"
        "suspected"
      ];
      meta = compatibility;
      health = meta.health or "unknown";
    in
    if !(builtins.elem health allowedHealthStates) then
      throw "Invalid compatibility health '${health}' for ${name}"
    else
      {
        health = health;
        scope = meta.scope or compatibilityScope;
        notes = meta.notes or [ ];
      };

  mkCompatibilityPolicy =
    {
      platform,
      toolkit ? "generic",
      extraEnv ? { },
      extraFlags ? [ ],
      meta,
      source ? "app-catalog",
      profileMeta ? { },
    }:
    {
      inherit
        platform
        toolkit
        extraEnv
        extraFlags
        source
        ;
      scope = meta.scope;
    }
    // profileMeta;

  mkInventoryRecord =
    {
      enable,
      desktopId,
      aliases ? [ ],
      meta,
      compatibilityPolicy,
      profileMeta ? { },
    }:
    {
      inherit aliases desktopId enable;
      health = meta.health;
      scope = meta.scope;
      notes = meta.notes;
      platform = compatibilityPolicy.platform;
      extraEnv = compatibilityPolicy.extraEnv;
      extraFlags = compatibilityPolicy.extraFlags;
      source = compatibilityPolicy.source;
      toolkit = compatibilityPolicy.toolkit;
    }
    // profileMeta;

  mkProfileMeta =
    {
      appId,
      profileId,
      defaultProfile,
      availableProfiles,
      isDefault,
    }:
    {
      profile = profileId;
      profileAppId = appId;
      profileDefault = defaultProfile;
      profileAvailable = availableProfiles;
      profileIsDefault = isDefault;
    };

  electronRepairProfiles = {
    xwayland-safe = {
      platform = "x11";
      extraEnv = {
        ELECTRON_OZONE_PLATFORM_HINT = "x11";
        NIXOS_OZONE_WL = "0";
      };
      extraFlags = [ "--ozone-platform=x11" ];
    };

    wayland-test = {
      platform = "wayland";
      extraEnv = {
        ELECTRON_OZONE_PLATFORM_HINT = "wayland";
        NIXOS_OZONE_WL = "1";
      };
      extraFlags = [ ];
    };
  };

  wrapWithNixGL =
    {
      pkg,
      name,
      binary ? null,
      platform ? "xcb",
      toolkit ? "generic",
      extraFlags ? [ ],
      extraEnv ? { },
      aliases ? [ ],
      mimeTypes ? [ ],
      execArgs ? "",
      dbusService ? null,
      compatibility ? { },
    }:
    let
      bin = if binary != null then binary else (pkg.meta.mainProgram or name);
      isWayland = platform == "wayland";
      platformEnv =
        if !isWayland then
          { QT_QPA_PLATFORM = "xcb"; }
        else if toolkit == "electron" then
          { ELECTRON_OZONE_PLATFORM_HINT = "wayland"; }
        else if toolkit == "qt" then
          { QT_QPA_PLATFORM = "wayland"; }
        else
          { };
      waylandFlags =
        if isWayland && toolkit == "electron" then
          [
            "--ozone-platform-hint=wayland"
            "--enable-wayland-ime"
          ]
        else
          [ ];
      allFlags = waylandFlags ++ extraFlags;
      allEnv = fcitxEnv // platformEnv // extraEnv;
    in
    pkgs.runCommand "${name}-nixgl"
      {
        nativeBuildInputs = [ pkgs.makeWrapper ];
      }
      ''
        mkdir -p $out/bin $out/share/applications
        if [ -d "${pkg}/share" ]; then
          for item in ${pkg}/share/*; do
            [ -e "$item" ] || continue
            itemName=$(basename "$item")
            [ "$itemName" = "applications" ] && continue
            [ "$itemName" = "dbus-1" ] && continue
            ln -s "$item" "$out/share/" 2>/dev/null || true
          done
        fi
        ${pkgs.lib.optionalString (dbusService != null) ''
          mkdir -p $out/share/dbus-1/services
          if [ -d "${pkg}/share/dbus-1/services" ]; then
            for service in ${pkg}/share/dbus-1/services/*.service; do
              [ -f "$service" ] || continue
              serviceName="${dbusService}"
              cp "$service" "$out/share/dbus-1/services/$serviceName"
              chmod +w "$out/share/dbus-1/services/$serviceName"
              ${pkgs.gnused}/bin/sed -i \
                "s|Exec=${pkg}/bin/.*|Exec=$out/bin/${name}|g" \
                "$out/share/dbus-1/services/$serviceName"
            done
          fi
        ''}
        if [ -d "${pkg}/share/applications" ]; then
          for desktop in ${pkg}/share/applications/*.desktop; do
            [ -f "$desktop" ] || continue
            cp "$desktop" "$out/share/applications/${name}.desktop"
            chmod +w "$out/share/applications/${name}.desktop"
            ${pkgs.gnused}/bin/sed -i \
              "s|Exec=${pkg}/bin/|Exec=$out/bin/|g; \
               s|Exec=${bin}|Exec=$out/bin/${name}|g; \
               s|Exec=env DESKTOPINTEGRATION=1 ${bin}|Exec=$out/bin/${name}|g; \
               s|Exec=env [^ ]* ${bin}|Exec=$out/bin/${name}|g" \
              "$out/share/applications/${name}.desktop"
            ${pkgs.lib.optionalString (dbusService != null) ''
              ${pkgs.gnused}/bin/sed -i "s|^DBusActivatable=.*|DBusActivatable=true|" \
                "$out/share/applications/${name}.desktop"
            ''}
            ${pkgs.lib.optionalString (execArgs != "") ''
              if grep -q "^Exec=" "$out/share/applications/${name}.desktop"; then
                ${pkgs.gnused}/bin/sed -i "s|^\(Exec=.*\)$|\1 ${execArgs}|" "$out/share/applications/${name}.desktop"
              fi
            ''}
            ${pkgs.lib.optionalString (mimeTypes != [ ]) ''
              mimeStr="${pkgs.lib.concatStringsSep ";" mimeTypes};"
              if grep -q "^MimeType=" "$out/share/applications/${name}.desktop"; then
                ${pkgs.gnused}/bin/sed -i "s|^MimeType=.*|MimeType=$mimeStr|" "$out/share/applications/${name}.desktop"
              else
                echo "MimeType=$mimeStr" >> "$out/share/applications/${name}.desktop"
              fi
            ''}
          done
        fi
        makeWrapper ${nixGLBin} $out/bin/${name} \
          --add-flags ${pkg}/bin/${bin} \
          ${
            pkgs.lib.concatMapStringsSep " \\\n      " (
              f: "--add-flags ${pkgs.lib.escapeShellArg (pkgs.lib.escapeShellArg f)}"
            ) allFlags
          } \
          --prefix PATH : ${
            pkgs.lib.makeBinPath [
              pkgs.xdg-utils
              pkgs.coreutils
              pkgs.gnugrep
              pkgs.gnused
            ]
          } \
          --prefix LD_LIBRARY_PATH : ${pkgs.fcitx5-gtk}/lib \
          ${pkgs.lib.concatStringsSep " \\\n      " (
            pkgs.lib.mapAttrsToList (
              k: v:
              "--set ${
                pkgs.lib.escapeShellArgs [
                  k
                  v
                ]
              }"
            ) allEnv
          )}
        ${pkgs.lib.concatMapStringsSep "\n      " (a: "ln -s $out/bin/${name} $out/bin/${a}") aliases}
      '';

  mkNixGLApp =
    {
      enable ? true,
      pkg,
      name,
      binary ? null,
      platform ? "xcb",
      toolkit ? "generic",
      extraFlags ? [ ],
      extraEnv ? { },
      aliases ? [ ],
      desktopName,
      comment,
      categories,
      icon,
      workingDirectory ? defaultWorkingDirectory,
      desktopSettings ? { },
      mimeTypes ? [ ],
      execArgs ? "",
      dbusService ? null,
      compatibility ? { },
      profileMeta ? { },
    }:
    let
      compatibilityMeta = normalizeCompatibilityMeta name compatibility;
      wrapped = wrapWithNixGL {
        inherit
          pkg
          name
          binary
          platform
          toolkit
          extraFlags
          extraEnv
          aliases
          mimeTypes
          execArgs
          dbusService
          compatibility
          ;
      };
      execPath = "${wrapped}/bin/${name}";
      allNames = [ name ] ++ aliases;
      compatibilityPolicy = mkCompatibilityPolicy {
        inherit
          platform
          toolkit
          extraEnv
          extraFlags
          ;
        meta = compatibilityMeta;
        inherit profileMeta;
      };
    in
    assert pkgs.lib.assertMsg (builtins.elem platform [
      "xcb"
      "x11"
      "wayland"
    ]) "Invalid platform '${platform}' for ${name}";
    assert pkgs.lib.assertMsg (builtins.elem toolkit [
      "generic"
      "qt"
      "electron"
    ]) "Invalid toolkit '${toolkit}' for ${name}";
    assert pkgs.lib.assertMsg (builtins.all (
      n: builtins.match "[A-Za-z0-9][A-Za-z0-9._+-]*" n != null
    ) allNames) "Invalid launcher name or alias for ${name}";
    assert pkgs.lib.assertMsg (
      builtins.length allNames == builtins.length (pkgs.lib.unique allNames)
    ) "Duplicate aliases within app ${name}";
    {
      package = wrapped;
      exec = execPath;
      shellAliases = pkgs.lib.listToAttrs (
        map (a: {
          name = a;
          value = execPath;
        }) allNames
      );
      binScripts = pkgs.lib.listToAttrs (
        map (a: {
          name = ".local/bin/${a}";
          value = {
            text = ''
              #!${pkgs.bash}/bin/bash
              exec ${execPath} "$@"
            '';
            executable = true;
          };
        }) allNames
      );
      desktopEntry = {
        name = desktopName;
        exec = "${execPath}${if execArgs != "" then " ${execArgs}" else ""}";
        terminal = false;
        type = "Application";
        inherit comment categories icon;
      }
      // pkgs.lib.optionalAttrs (desktopSettings != { } || workingDirectory != null) {
        settings =
          desktopSettings // pkgs.lib.optionalAttrs (workingDirectory != null) { Path = workingDirectory; };
      }
      // pkgs.lib.optionalAttrs (mimeTypes != [ ]) { mimeType = mimeTypes; };
      mimeAssoc =
        if mimeTypes != [ ] then
          pkgs.lib.listToAttrs (
            map (m: {
              name = m;
              value = [ "${name}.desktop" ];
            }) mimeTypes
          )
        else
          { };
      inventory = mkInventoryRecord {
        inherit enable aliases compatibilityPolicy;
        desktopId = name;
        meta = compatibilityMeta;
        inherit profileMeta;
      };
      inherit compatibilityPolicy;
    };

  mkCatalogNixGLApp =
    catalogId:
    {
      enable ? true,
      name ? catalogId,
      ...
    }@args:
    {
      inherit enable;
      render =
        _catalogId:
        pkgs.lib.listToAttrs [
          {
            name = name;
            value =
              (mkNixGLApp (
                builtins.removeAttrs args [ "enable" ]
                // {
                  inherit enable;
                  inherit name;
                }
              ))
              // {
                desktopId = name;
              };
          }
        ];
    };

  mkStandardNixGLApp =
    catalogId:
    {
      enable ? true,
      name ? catalogId,
      pkg,
      desktopName ? "${name} (nixGL)",
      comment ? desktopName,
      icon ? name,
      # Sugar flags — centralize the host-specific NVIDIA/XWayland workarounds so
      # each affected app opts in with one line instead of hand-copying env + flags
      # (which silently drift across the catalog). All resolve into
      # platform/extraEnv/extraFlags below and are stripped before reaching the
      # closed-pattern mkNixGLApp.
      repairProfile ? null, # reuse an electronRepairProfiles entry, e.g. "xwayland-safe"
      disableVulkan ? false, # defeat nixGL's prepended NVIDIA Vulkan ICD via VK_DRIVER_FILES
      disableChromiumVulkan ? false, # stop Chromium/Electron's ANGLE-Vulkan GPU probe
      gtkRenderer ? null, # force a GTK4 GSK renderer + skip its Vulkan probe, e.g. "gl"
      ...
    }@args:
    let
      profile =
        if repairProfile == null then
          { }
        else
          electronRepairProfiles.${repairProfile}
            or (throw "Unknown Electron repair profile '${repairProfile}' for ${name}");
      # Host-wide NVIDIA Vulkan-ICD crash mitigation (see MEMORY / cozy + anki).
      # Filenames key off `name`, matching the hand-written entries byte-for-byte.
      vulkanEnv = pkgs.lib.optionalAttrs disableVulkan {
        VK_DRIVER_FILES = "/run/nonexistent/${name}-disable-vulkan-driver.json";
        VK_ICD_FILENAMES = "/run/nonexistent/${name}-disable-vulkan-icd.json";
      };
      gtkEnv = pkgs.lib.optionalAttrs (gtkRenderer != null) {
        GDK_DISABLE = "vulkan";
        GSK_RENDERER = gtkRenderer;
      };
      chromiumVulkanFlags = pkgs.lib.optionals disableChromiumVulkan [
        "--disable-vulkan"
        "--disable-features=Vulkan,VulkanFromANGLE,DefaultANGLEVulkan"
      ];
      # App-supplied platform/extraEnv/extraFlags win over the profile/synthesized ones.
      mergedPlatform = args.platform or profile.platform or "xcb";
      mergedEnv = (profile.extraEnv or { }) // vulkanEnv // gtkEnv // (args.extraEnv or { });
      mergedFlags = (profile.extraFlags or [ ]) ++ chromiumVulkanFlags ++ (args.extraFlags or [ ]);
    in
    mkCatalogNixGLApp catalogId (
      builtins.removeAttrs args [
        "enable"
        "repairProfile"
        "disableVulkan"
        "disableChromiumVulkan"
        "gtkRenderer"
        "platform"
        "extraEnv"
        "extraFlags"
      ]
      // {
        inherit
          enable
          name
          pkg
          desktopName
          comment
          icon
          ;
        platform = mergedPlatform;
        toolkit = args.toolkit or (if repairProfile != null then "electron" else "generic");
        extraEnv = mergedEnv;
        extraFlags = mergedFlags;
      }
    );

  mkCustomApp =
    catalogId:
    {
      enable ? true,
      platform ? "system",
      extraEnv ? { },
      extraFlags ? [ ],
      compatibility ? { },
      package ? null,
      shellAliases ? { },
      binScripts ? { },
      desktopId ? catalogId,
      desktopEntry,
      mimeAssoc ? { },
      workingDirectory ? defaultWorkingDirectory,
    }:
    let
      compatibilityMeta = normalizeCompatibilityMeta desktopId compatibility;
      compatibilityPolicy = mkCompatibilityPolicy {
        inherit platform extraEnv extraFlags;
        meta = compatibilityMeta;
      };
      aliases = builtins.attrNames shellAliases;
      desktopEntryHasPath = (desktopEntry.settings or { }) ? Path;
      desktopEntrySettings =
        (desktopEntry.settings or { })
        // pkgs.lib.optionalAttrs (workingDirectory != null && !desktopEntryHasPath) {
          Path = workingDirectory;
        };
      desktopEntryWithDefaults =
        desktopEntry
        // pkgs.lib.optionalAttrs (desktopEntrySettings != { }) { settings = desktopEntrySettings; };
    in
    {
      inherit enable;
      render =
        _catalogId:
        pkgs.lib.listToAttrs [
          {
            name = desktopId;
            value = {
              inherit
                package
                shellAliases
                binScripts
                desktopId
                mimeAssoc
                compatibilityPolicy
                ;
              desktopEntry = desktopEntryWithDefaults;
              inventory = mkInventoryRecord {
                inherit
                  enable
                  aliases
                  desktopId
                  compatibilityPolicy
                  ;
                meta = compatibilityMeta;
              };
            };
          }
        ];
    };

  standardApp =
    args@{
      enable ? true,
      ...
    }:
    {
      inherit enable;
      render = catalogId: (mkStandardNixGLApp catalogId args).render catalogId;
    };

  customApp =
    args@{
      enable ? true,
      ...
    }:
    {
      inherit enable;
      render = catalogId: (mkCustomApp catalogId args).render catalogId;
    };

  electronProfiledApp =
    args@{
      enable ? true,
      ...
    }:
    {
      inherit enable;
      render =
        catalogId:
        let
          baseArgs = builtins.removeAttrs args [ "enable" ];
          name = baseArgs.name or catalogId;
          defaultProfile = baseArgs.defaultProfile;
          exposedProfiles = baseArgs.exposedProfiles;
          availableProfiles = pkgs.lib.unique ([ defaultProfile ] ++ exposedProfiles);
          profileLabels = baseArgs.profileLabels or { };
          profileBaseArgs = builtins.removeAttrs baseArgs [
            "defaultProfile"
            "exposedProfiles"
            "profileLabels"
          ];
          renderProfile =
            profileId:
            let
              profileDef =
                electronRepairProfiles.${profileId}
                  or (throw "Unknown Electron repair profile '${profileId}' for ${name}");
              isDefault = profileId == defaultProfile;
              profileName = if isDefault then name else "${name}-${profileId}";
              profileLabel = profileLabels.${profileId} or profileId;
            in
            {
              name = profileName;
              value =
                (mkNixGLApp (
                  profileBaseArgs
                  // {
                    inherit enable;
                    name = profileName;
                    aliases = if isDefault then (profileBaseArgs.aliases or [ ]) else [ ];
                    desktopName =
                      if isDefault then
                        profileBaseArgs.desktopName
                      else
                        "${profileBaseArgs.desktopName} (${profileLabel})";
                    comment =
                      if isDefault then profileBaseArgs.comment else "${profileBaseArgs.comment} (${profileLabel})";
                    platform = profileDef.platform;
                    toolkit = "electron";
                    extraEnv = profileDef.extraEnv // (profileBaseArgs.extraEnv or { });
                    extraFlags = profileDef.extraFlags ++ (profileBaseArgs.extraFlags or [ ]);
                    profileMeta = mkProfileMeta {
                      appId = name;
                      profileId = profileId;
                      inherit defaultProfile;
                      availableProfiles = availableProfiles;
                      isDefault = isDefault;
                    };
                  }
                ))
                // {
                  desktopId = profileName;
                };
            };
        in
        pkgs.lib.listToAttrs (map renderProfile availableProfiles);
    };

in
{
  inherit
    standardApp
    customApp
    electronProfiledApp
    electronRepairProfiles
    ;

  # Aggregate an apps catalog into the final output attrset consumed by
  # modules/nixgl-runtime.nix.
  buildCatalog =
    {
      apps,
      enabledApps ? null,
    }:
    let
      enabledCatalogApps = pkgs.lib.filterAttrs (_: app: app.enable) apps;
      exportedElectronRepairProfiles = electronRepairProfiles;
      mergeUnique =
        context: values:
        pkgs.lib.foldl' (
          acc: value:
          let
            duplicates = pkgs.lib.intersectLists (builtins.attrNames acc) (builtins.attrNames value);
          in
          if duplicates != [ ] then
            throw "Duplicate ${context} in app catalog: ${pkgs.lib.concatStringsSep ", " duplicates}"
          else
            acc // value
        ) { } values;
      mergeRenderedApps = mergeUnique "desktop IDs";
      # Reuse the same lazy render result for inventory and active launchers.
      renderedByCatalogId = pkgs.lib.mapAttrs (catalogId: value: value.render catalogId) apps;
      renderedCatalogApps = mergeRenderedApps (pkgs.lib.attrValues renderedByCatalogId);
      requestedAppIds =
        if enabledApps == null then builtins.attrNames enabledCatalogApps else enabledApps;
      unknownAppIds = pkgs.lib.subtractLists (builtins.attrNames apps) requestedAppIds;
      selectedApps = mergeRenderedApps (
        pkgs.lib.attrValues (
          pkgs.lib.filterAttrs (name: _: pkgs.lib.elem name requestedAppIds) renderedByCatalogId
        )
      );
    in
    if unknownAppIds != [ ] then
      throw "Unknown apps in enabledApps: ${pkgs.lib.concatStringsSep ", " unknownAppIds}"
    else
      {
        enabledApps = builtins.attrNames selectedApps;
        electronRepairProfiles = exportedElectronRepairProfiles;
        compatibilityPolicies = pkgs.lib.mapAttrs (_: app: app.compatibilityPolicy) renderedCatalogApps;
        appInventory = pkgs.lib.mapAttrs (_: app: app.inventory) renderedCatalogApps;
        packages = pkgs.lib.filter (pkg: pkg != null) (
          pkgs.lib.mapAttrsToList (_: app: app.package) selectedApps
        );
        shellAliases = mergeUnique "shell aliases" (
          map (app: app.shellAliases) (pkgs.lib.attrValues selectedApps)
        );
        binScripts = mergeUnique "launcher paths" (
          map (app: app.binScripts) (pkgs.lib.attrValues selectedApps)
        );
        desktopEntries = pkgs.lib.listToAttrs (
          pkgs.lib.mapAttrsToList (_: app: {
            name = app.desktopId;
            value = app.desktopEntry;
          }) selectedApps
        );
        mimeAssociations = pkgs.lib.zipAttrsWith (
          _: values: pkgs.lib.unique (pkgs.lib.concatLists values)
        ) (map (app: app.mimeAssoc) (pkgs.lib.attrValues selectedApps));
      };
}
