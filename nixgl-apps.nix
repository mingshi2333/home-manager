{
  config,
  pkgs,
  nixGLBin,
  fcitxEnv,
  codexDesktopLinux,
  claudeDesktopDebian,
  enabledApps ? null,
  ...
}:

let
  system = pkgs.stdenv.hostPlatform.system;
  codexDesktopPkg = codexDesktopLinux.packages.${system}.default;

  # The upstream aaddrick flake pins Claude Desktop 1.12603.1, whose minified
  # bundle emits the `--add-dir` dispatch loop at two call sites. Its #649
  # guard patch asserts a single occurrence and aborts the build. Rebuild the
  # package from a locally patched copy of the upstream source so the guard
  # filters every occurrence instead of bailing out.
  #
  # The upstream FHS sandbox (buildFHSEnv) replaces the host /usr, so Claude
  # Desktop never sees the host's git and prompts to install it on every
  # launch. The git patch adds git to the sandbox targetPkgs.
  claudeDesktopSrc = pkgs.applyPatches {
    name = "claude-desktop-debian-patched";
    src = claudeDesktopDebian;
    patches = [
      ./patches/claude-desktop-adddir-guard.patch
      ./patches/claude-desktop-fhs-git.patch
    ];
  };
  # NOTE (import-from-derivation): callPackage-ing build files out of the built
  # `claudeDesktopSrc` derivation forces Nix to realize it during evaluation, so
  # `nix flake check` / pure offline eval must build it first. A clean IFD-free
  # fix means vendoring the whole upstream subtree (build.sh + scripts/ + nix/)
  # with both patches pre-applied — claude-desktop.nix uses `sourceRoot = ./..`
  # and runs build.sh from it, so vendoring only the nix files does not build.
  # Deferred: the impact is limited to pure eval (home-manager switch builds it
  # anyway) and full vendoring adds ongoing maintenance against the pinned rev.
  claudeDesktopNodePty = pkgs.callPackage "${claudeDesktopSrc}/nix/node-pty.nix" { };
  claudeDesktopUnwrapped = pkgs.callPackage "${claudeDesktopSrc}/nix/claude-desktop.nix" {
    node-pty = claudeDesktopNodePty;
  };
  claudeDesktopPkg = pkgs.callPackage "${claudeDesktopSrc}/nix/fhs.nix" {
    claude-desktop = claudeDesktopUnwrapped;
  };
  compatibilityScope = "fedora-kde-wayland";
  defaultWorkingDirectory = "${
    config.xdg.userDirs.download or "${config.home.homeDirectory}/Downloads"
  }/nix";
  allowedHealthStates = [
    "affected"
    "suspected"
    "healthy"
    "unknown"
  ];

  normalizeCompatibilityMeta =
    name: compatibility:
    let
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
      extraEnv ? { },
      extraFlags ? [ ],
      meta,
      source ? "app-catalog",
      profileMeta ? { },
    }:
    {
      inherit
        platform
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
        if isWayland then { ELECTRON_OZONE_PLATFORM_HINT = "wayland"; } else { QT_QPA_PLATFORM = "xcb"; };
      waylandFlags =
        if isWayland then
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
          ${pkgs.lib.concatMapStringsSep " \\\n      " (f: "--add-flags \"${f}\"") allFlags} \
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
            pkgs.lib.mapAttrsToList (k: v: "--set ${k} ${v}") allEnv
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
        inherit platform extraEnv extraFlags;
        meta = compatibilityMeta;
        inherit profileMeta;
      };
    in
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
      render =
        catalogId: (mkStandardNixGLApp catalogId (builtins.removeAttrs args [ "enable" ])).render catalogId;
    };

  customApp =
    args@{
      enable ? true,
      ...
    }:
    {
      inherit enable;
      render =
        catalogId: (mkCustomApp catalogId (builtins.removeAttrs args [ "enable" ])).render catalogId;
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

  lenovoLegionBinScripts = {
    ".local/bin/lenovo-legion-pkexec" = {
      text = ''
        #!${pkgs.bash}/bin/bash
        export SHELL=/bin/bash
        exec ${pkgs.util-linux}/bin/pkexec ${pkgs.lenovo-legion}/bin/legion_cli "$@"
      '';
      executable = true;
    };

    ".local/bin/lenovo-legion-gui-pkexec" = {
      text = ''
        #!${pkgs.bash}/bin/bash
        export SHELL=/bin/bash
        exec ${pkgs.util-linux}/bin/pkexec ${pkgs.lenovo-legion}/bin/legion_gui "$@"
      '';
      executable = true;
    };
  };

  apps = {

    gearlever = standardApp {
      pkg = pkgs.gearlever;
      gtkRenderer = "gl";
      compatibility = {
        health = "healthy";
        notes = [
          "GTK renderer override (gtkRenderer = gl) runtime-validated 2026-07-01: launch + 15s survival, no coredump."
        ];
      };
      desktopName = "Gear Lever (nixGL)";
      comment = "Manage AppImages with Gear Lever (wrapped by nixGL)";
      categories = [
        "GTK"
        "Utility"
      ];
      icon = "it.mijorus.gearlever";
      mimeTypes = [ "application/vnd.appimage" ];
      execArgs = "%U";
    };

    podman-desktop = standardApp {
      pkg = pkgs.podman-desktop;
      platform = "wayland";
      compatibility = {
        health = "healthy";
        notes = [ "Wayland launch path is the intended default on this host." ];
      };
      desktopName = "Podman Desktop (nixGL)";
      comment = "Podman Desktop (nixGL)";
      categories = [
        "Development"
        "Utility"
        "X-Virtualization"
      ];
      icon = "podman-desktop";
    };

    cozy = standardApp {
      pkg = pkgs.cozy;
      platform = "x11";
      # GTK4's GSK renderer probes Vulkan on window realize and SIGSEGVs in the
      # NVIDIA Vulkan ICD on this host; gtkRenderer forces the GL renderer and
      # skips the probe (same as gearlever).
      gtkRenderer = "gl";
      compatibility = {
        health = "healthy";
        notes = [
          "Pinned to XWayland until a native Wayland stance is proven."
          "GTK4 GSK Vulkan probe crashed in the NVIDIA Vulkan ICD on startup; disabled via gtkRenderer = \"gl\". Runtime-validated 2026-07-01: launch + 15s survival, no coredump."
        ];
      };
      desktopName = "cozy (nixGL)";
      comment = "cozy (nixGL)";
      categories = [
        "Development"
        "Utility"
        "X-Virtualization"
      ];
      icon = "cozy";
    };

    qq = electronProfiledApp {
      enable = false;
      pkg = pkgs.qq;
      defaultProfile = "xwayland-safe";
      exposedProfiles = [ "wayland-test" ];
      profileLabels = {
        xwayland-safe = "Safe";
        wayland-test = "Wayland test";
      };
      compatibility = {
        health = "affected";
        notes = [
          "Default profile is pinned to XWayland while clipboard and long-session regressions are under repair."
        ];
      };
      desktopName = "QQ (nixGL)";
      comment = "QQ Instant Messaging (nixGL)";
      categories = [
        "Network"
        "InstantMessaging"
      ];
      icon = "qq";
    };

    wechat = standardApp {
      pkg = pkgs.wechat;
      platform = "wayland";
      compatibility = {
        health = "suspected";
        notes = [ "Wayland path is explicit, but recurring host-specific issues are still under review." ];
      };
      desktopName = "wechat (nixGL)";
      comment = "wechat Instant Messaging (nixGL)";
      categories = [
        "Network"
        "InstantMessaging"
      ];
      icon = "wechat";
    };

    zotero = standardApp {
      pkg = pkgs.zotero;
      platform = "x11";
      extraEnv = {
        GTK_IM_MODULE_FILE = "${config.home.homeDirectory}/.nix-profile/etc/gtk-3.0/immodules.cache";
      };
      compatibility = {
        health = "affected";
        notes = [ "Startup instability remains unresolved on Fedora KDE Wayland." ];
      };
      desktopName = "Zotero (nixGL)";
      comment = "Zotero (nixGL)";
      categories = [
        "Office"
        "Utility"
      ];
      icon = "zotero";
    };

    obsidian = standardApp {
      pkg = pkgs.obsidian;
      repairProfile = "xwayland-safe";
      # Electron on this NVIDIA host hits the same Chromium GPU Vulkan-ICD crash
      # class as tradingview/codex/claude — guard it preemptively (zero-cost for
      # GL-rendered Electron).
      disableVulkan = true;
      disableChromiumVulkan = true;
      compatibility = {
        health = "healthy";
        notes = [
          "Electron note-taking app wrapped with nixGL; pinned to XWayland with the NVIDIA Vulkan-ICD guard like the other Electron catalog apps."
          "GPU acceleration AUTHORITATIVELY CONFIRMED 2026-07-03 via getGPUFeatureStatus / chrome://gpu through the full nixGL stack: active GL_RENDERER = ANGLE-OpenGL over NVIDIA 595.71.05; Canvas/Compositing/Rasterization/WebGL/WebGPU/VideoDecode all hardware-accelerated (a --disable-gpu control flips the whole map to software, proving it genuine)."
          "The recurring 'MESA-LOADER: failed to open /run/opengl-driver/lib/gbm/dri_gbm.so' line is purely COSMETIC: nixpkgs mesa-libgbm bakes in that NixOS-only backend path (absent on Fedora), so Chromium's GBM native-buffer PROBE misses — it never touches the ANGLE-OpenGL render path. Rejected fixes: --use-gl=desktop (GPU fatals), --disable-gpu (kills accel), --render-node-override (redundant no-op, single render node), --ozone-platform=wayland (fights the XWayland/fcitx pin + Vulkan guard). Only lever that would silence the line: extraEnv GBM_BACKENDS_PATH=/usr/lib64/gbm — deliberately NOT applied, the warning is harmless."
          "Why disableVulkan/disableChromiumVulkan and NOT the Vulkan backend: tested 2026-07-03 with --use-angle=vulkan + --enable-features=Vulkan and no guard — ANGLE briefly enumerates a Vulkan 1.4.329 device on the RTX 4060 but the GPU process then SIGSEGVs (exit 139) 3x in a row, Chromium's 3-strikes disables the GPU, and gpu_compositing falls back to disabled_software. nixGL's NVIDIA Vulkan ICD is broken here; ANGLE-OpenGL is the only stable hardware path. Keep Vulkan disabled."
        ];
      };
      desktopName = "Obsidian (nixGL)";
      comment = "Obsidian knowledge base (nixGL)";
      categories = [
        "Office"
        "Utility"
      ];
      icon = "obsidian";
      mimeTypes = [ "x-scheme-handler/obsidian" ];
      execArgs = "%u";
    };

    readest = standardApp {
      pkg = pkgs.readest;
      platform = "x11";
      # NOTE: platform=x11 is a NO-OP for a pure GTK app (it only sets
      # QT_QPA_PLATFORM), so readest actually runs on NATIVE WAYLAND — which is
      # what we want here: sharp on this fractional-scaling setup, and the
      # XWayland GL path crashes (see notes).
      # WEBKIT_DISABLE_DMABUF_RENDERER forces WebKit onto SHM/software
      # compositing. WebKitGTK's DMABUF/GBM accelerated path is broken on NVIDIA
      # (upstream WONTFIX webkit.org/262607 — NVIDIA GBM lacks the formats WebKit
      # requests → blank windows / Error-71 crashes), so this is the documented
      # NVIDIA escape hatch. Cost: CPU compositing (the perceptible lag).
      extraEnv = {
        WEBKIT_DISABLE_DMABUF_RENDERER = "1";
      };
      compatibility = {
        health = "healthy";
        notes = [
          "Tauri ebook reader (WebKitGTK 4.1 / GTK3), NATIVE WAYLAND, nixGL-wrapped. Stable + sharp, but SOFTWARE-composited: WebKitGTK GPU/DMABUF compositing is broken on NVIDIA (upstream WONTFIX) and dead-by-default under nixGL (the /run/opengl-driver/lib/gbm loader miss)."
          "Lag investigated 2026-07-04 (full config matrix tested): the ONLY GPU-accelerating config (GDK_BACKEND=x11 + DMABUF on) does reach the RTX 4060 but SIGSEGVs in libnvidia-eglcore within tens of seconds AND is XWayland-blurry on fractional scaling — disqualified. GBM_BACKENDS_PATH=/usr/lib64/gbm does NOT help WebKit (unlike Chromium — GDK GL-init fails upstream) and busy-loops at 73% CPU with DMABUF on. Current config is the least-laggy STABLE option; a real fix needs upstream (WebKitGTK GTK4 NVIDIA-Wayland GL) or an Electron-based reader."
        ];
      };
      desktopName = "Readest (nixGL)";
      comment = "Modern ebook reader supporting EPUB, MOBI, CBZ and more (nixGL)";
      categories = [
        "Office"
        "Viewer"
      ];
      icon = "readest";
      # Ebook-specific types only. Deliberately NOT application/pdf (pinned to
      # chromium in desktop-entries.nix) or text/plain (would hijack Kate).
      mimeTypes = [
        "application/epub+zip"
        "application/x-mobipocket-ebook"
        "application/vnd.amazon.ebook"
        "application/vnd.amazon.mobi8-ebook"
        "application/x-cbz"
        "application/x-cbr"
        "application/x-cb7"
        "application/x-cbt"
        "application/x-fictionbook+xml"
        "application/x-zip-compressed-fb2"
        "application/x-sony-bbeb"
      ];
      execArgs = "%U";
    };

    anki = standardApp {
      pkg = pkgs.anki;
      platform = "xcb";
      # QtWebEngine's RhiGpuInfo GPU-vendor probe spins up a Qt Vulkan instance
      # that dlopens the NVIDIA Vulkan ICD and SIGSEGVs in its constructor;
      # disableVulkan points the loader at a nonexistent manifest so
      # QVulkanInstance::create() fails gracefully. OpenGL (GLX/EGL) unaffected.
      disableVulkan = true;
      compatibility = {
        health = "healthy";
        notes = [
          "Qt6 + QtWebEngine flashcard app wrapped with nixGL on Fedora KDE Wayland; pinned to XWayland (xcb) like the other Qt desktop apps. Disables Vulkan ICD discovery via VK_DRIVER_FILES after QtWebEngine's RhiGpuInfo vendor probe crashed in the NVIDIA Vulkan ICD on startup. Runtime-validated 2026-07-01: launch + 15s survival, no coredump."
        ];
      };
      desktopName = "Anki (nixGL)";
      comment = "Spaced-repetition flashcards (nixGL)";
      categories = [
        "Education"
        "Languages"
      ];
      icon = "anki";
      mimeTypes = [
        "application/x-apkg"
        "application/x-colpkg"
        "application/x-ankiaddon"
      ];
      execArgs = "%f";
    };

    tracy = standardApp {
      pkg = pkgs.tracy;
      platform = "x11";
      compatibility = {
        health = "healthy";
        notes = [ "XWayland mode is currently the expected stable path." ];
      };
      desktopName = "Tracy Profiler (nixGL)";
      comment = "Real-time frame profiler (nixGL)";
      categories = [
        "Development"
        "Debugger"
        "Profiling"
      ];
      icon = "tracy";
    };
    element = standardApp {
      pkg = pkgs.element-desktop;
      name = "element-desktop";
      platform = "wayland";
      compatibility = {
        health = "healthy";
        notes = [ "Electron Wayland launch path is explicitly declared for this host." ];
      };
      desktopName = "element-desktop (nixGL)";
      comment = "element-desktop (nixGL)";
      categories = [
        "Network"
        "InstantMessaging"
      ];
      icon = "element-desktop";
    };

    tradingview = standardApp {
      pkg = pkgs.tradingview;
      repairProfile = "xwayland-safe";
      disableVulkan = true;
      disableChromiumVulkan = true;
      # --use-gl=desktop forces native GL instead of ANGLE (a real rendering-path
      # choice, kept explicit rather than folded into disableChromiumVulkan).
      extraFlags = [ "--use-gl=desktop" ];
      compatibility = {
        health = "healthy";
        notes = [
          "Pinned to XWayland and disables Chromium Vulkan probing after GPU child processes crashed in the NVIDIA Vulkan ICD. Runtime-validated 2026-07-01: launch + 15s survival, no coredump."
        ];
      };
      desktopName = "TradingView (nixGL)";
      comment = "TradingView Desktop (nixGL)";
      categories = [
        "Office"
        "Finance"
      ];
      icon = "tradingview";
      mimeTypes = [ "x-scheme-handler/tradingview" ];
      execArgs = "%U";
    };

    codex-desktop = standardApp {
      pkg = codexDesktopPkg;
      name = "codex-desktop";
      binary = "codex-desktop";
      repairProfile = "xwayland-safe";
      # Preemptive guard for the same NVIDIA Vulkan-ICD crash class as tradingview.
      disableVulkan = true;
      disableChromiumVulkan = true;
      extraEnv = {
        CODEX_CLI_PATH = "${pkgs.codex}/bin/codex";
      };
      compatibility = {
        health = "healthy";
        notes = [
          "Wrapped with nixGL on Fedora KDE Wayland; upstream launcher supports XWayland-first startup and codex:// callbacks."
          "Preemptively disables Vulkan (VK_DRIVER_FILES + Chromium --disable-vulkan) to avoid the NVIDIA Vulkan-ICD GPU-process SIGSEGV that hit tradingview. Runtime-validated 2026-07-01: launch + 15s survival, no coredump."
        ];
      };
      desktopName = "Codex Desktop (nixGL)";
      comment = "Codex Desktop for Linux (nixGL)";
      categories = [
        "Development"
      ];
      icon = "codex-desktop";
      mimeTypes = [
        "x-scheme-handler/codex"
        "x-scheme-handler/codex-browser-sidebar"
      ];
      execArgs = "%u";
    };

    claude-desktop = standardApp {
      pkg = claudeDesktopPkg;
      name = "claude-desktop";
      binary = "claude-desktop";
      repairProfile = "xwayland-safe";
      # Preemptive guard for the same NVIDIA Vulkan-ICD crash class as tradingview
      # (Electron GPU child probing Vulkan). Zero-cost for GL-rendered Electron;
      # the env is inherited by the Chromium subprocess and the bwrap sandbox.
      disableVulkan = true;
      disableChromiumVulkan = true;
      compatibility = {
        health = "healthy";
        notes = [
          "Wrapped with nixGL on Fedora KDE Wayland; uses the aaddrick Claude Desktop Debian flake FHS package so MCP servers have a conventional runtime environment."
          "Preemptively disables Vulkan (VK_DRIVER_FILES + Chromium --disable-vulkan) to avoid the NVIDIA Vulkan-ICD GPU-process SIGSEGV that hit tradingview. Runtime-validated 2026-07-01: launch + 15s survival, no coredump; graceful SIGTERM exits cleanly."
        ];
      };
      desktopName = "Claude Desktop (nixGL)";
      comment = "Claude Desktop for Linux (nixGL)";
      categories = [
        "Development"
      ];
      icon = "claude-desktop";
      mimeTypes = [
        "x-scheme-handler/claude"
      ];
      execArgs = "%u";
    };

    ayugram = standardApp {
      pkg = pkgs.ayugram-desktop;
      name = "com.ayugram.desktop";
      binary = "AyuGram";
      extraEnv = {
        QT_QPA_PLATFORM = "xcb";
        QTWEBENGINE_DISABLE_SANDBOX = "1";
        WEBKIT_DISABLE_DMABUF_RENDERER = "1";
      };
      compatibility = {
        health = "suspected";
        notes = [
          "Pinned to XWayland as the Telegram-compatible tg:// handler; WebKit webviews keep GPU painting but avoid DMABUF to reduce surfaceless EGL aborts."
        ];
      };
      aliases = [
        "AyuGram"
        "Ayugram"
        "ayugram"
        "ayugram-desktop"
      ];
      desktopName = "Ayugram Desktop";
      comment = "Ayugram Desktop (nixGL)";
      categories = [
        "Network"
        "InstantMessaging"
      ];
      icon = "com.ayugram.desktop";
      mimeTypes = [ "x-scheme-handler/tg" ];
      execArgs = "-- %u";
      dbusService = "com.ayugram.desktop.service";
    };

    lenovo-legion = customApp {
      compatibility = {
        health = "unknown";
        notes = [
          "Privileged helper is cataloged for inventory visibility but is outside nixGL wrapper policy."
        ];
      };
      shellAliases = {
        legionpk = "lenovo-legion-pkexec";
      };
      binScripts = lenovoLegionBinScripts;
      desktopId = "lenovo-legion-gui-pkexec";
      desktopEntry = {
        name = "Lenovo Legion Control (pkexec)";
        exec = "${config.home.homeDirectory}/.local/bin/lenovo-legion-gui-pkexec";
        terminal = false;
        type = "Application";
        comment = "Lenovo Legion Control via pkexec";
        categories = [
          "Utility"
          "System"
        ];
        icon = "computer";
      };
    };
  };

in
let
  enabledCatalogApps = pkgs.lib.filterAttrs (_: app: app.enable) apps;
  exportedElectronRepairProfiles = electronRepairProfiles;
  mergeRenderedApps = renderedApps: pkgs.lib.foldl' (acc: value: acc // value) { } renderedApps;
  renderedCatalogApps = mergeRenderedApps (
    pkgs.lib.mapAttrsToList (catalogId: value: value.render catalogId) apps
  );
  requestedAppIds =
    if enabledApps == null then builtins.attrNames enabledCatalogApps else enabledApps;
  selectedAppDefs = pkgs.lib.filterAttrs (name: _: pkgs.lib.elem name requestedAppIds) apps;
  selectedApps = mergeRenderedApps (
    pkgs.lib.mapAttrsToList (catalogId: value: value.render catalogId) selectedAppDefs
  );
in
{
  enabledApps = builtins.attrNames selectedApps;
  electronRepairProfiles = exportedElectronRepairProfiles;
  compatibilityPolicies = pkgs.lib.mapAttrs (_: app: app.compatibilityPolicy) renderedCatalogApps;
  appInventory = pkgs.lib.mapAttrs (_: app: app.inventory) renderedCatalogApps;
  packages = pkgs.lib.filter (pkg: pkg != null) (
    pkgs.lib.mapAttrsToList (_: app: app.package) selectedApps
  );
  shellAliases = pkgs.lib.foldl' (acc: app: acc // app.shellAliases) { } (
    pkgs.lib.attrValues selectedApps
  );
  binScripts = pkgs.lib.foldl' (acc: app: acc // app.binScripts) { } (
    pkgs.lib.attrValues selectedApps
  );
  desktopEntries = pkgs.lib.listToAttrs (
    pkgs.lib.mapAttrsToList (_: app: {
      name = app.desktopId;
      value = app.desktopEntry;
    }) selectedApps
  );
  mimeAssociations = pkgs.lib.foldl' (acc: app: acc // app.mimeAssoc) { } (
    pkgs.lib.attrValues selectedApps
  );
}
