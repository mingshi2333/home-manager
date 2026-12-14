# Home Manager Configuration

Fedora KDE Wayland desktop configuration managed with Nix flakes and Home Manager.

This repository is intentionally kept as a deployable configuration repo: Nix modules,
package expressions, source pins, operational scripts, and tests. Local workspaces,
generated planning notes, cache files, and editor state are ignored.

## Layout

- `flake.nix` / `flake.lock` - pinned flake inputs and the `mingshi` Home Manager output
- `home.nix` - shared composition root
- `hosts/mingshi/home.nix` - host identity and home directory
- `profiles/` - thin module groups
- `modules/` - Home Manager modules and activation hooks
- `lib/` - nixGL wrapping engine and DSL definitions (`lib/nixgl-wrapper.nix`)
- `overlays/` - narrowly scoped temporary upstream compatibility repairs
- `apps/` - per-application nixGL-wrapped catalog (auto-discovered from `apps/*.nix`)
- `nixgl-noimpure.nix` - local pure nixGL wrapper implementation
- `packages/` - custom package expressions
- `sources/` - source metadata for custom packages
- `nvidia/` - NVIDIA runtime metadata (`nvidia/driver.json`) consumed by nixGL
- `ops/` - maintenance scripts used by helper aliases
- `tests/` - shell checks for generated config boundaries

`flake.nix` only composes these layers. Tooling lives in `ops/default.nix`,
sandboxed gates in `tests/checks.nix`, and shared desktop defaults/generation in
`lib/desktop-defaults.nix` and `lib/desktop-item.nix`.

## Common Commands

```bash
hms   # apply current locked configuration; no version updates or metadata refresh
hms -n # preview activation without changing the home environment
hmu   # update flake inputs, refresh metadata, then switch
hmr   # roll back the previous Home Manager generation
hmb   # build under the XDG state directory and keep a browsable result link
hmgc  # clean old generations, run Nix GC, then optimise the Nix store
```

`hmu` deliberately accepts no arguments: `hmu -n` is rejected before updating
anything. Use `hms -n` for a switch-only preview. `hmb` keeps the last successful
`result` link if a new build fails, and refuses to overwrite a regular user file.
All helper commands share `local.hm.repository` (defaults to this repository).

The direct switch command is:

```bash
nix run .#home-manager -- switch --flake .
```

After a Fedora NVIDIA driver upgrade, refresh host metadata explicitly with
`nix run .#update`, review the diff, then run `hms`. The refresher never activates
anything, preserves unchanged pins, and writes each changed pin atomically.

## Adding GUI Apps

Regular nixGL-wrapped applications belong in `apps/<name>.nix` (auto-discovered):

```nix
{ pkgs, standardApp, ... }:

standardApp {
  pkg = pkgs.myapp;
  platform = "wayland";
  categories = [ "Utility" ];
  mimeTypes = [ "x-scheme-handler/myapp" ];
  execArgs = "%U";
}
```

Use `standardApp` for normal nixGL wrappers and `customApp` for hand-written
launchers, `pkexec` helpers, or applications that need unusual desktop metadata.
Desktop entries default to `config.xdg.userDirs.download + "/nix"` as their
working directory. Set `workingDirectory` only when an app needs a different
default or `null` to omit `Path=`.

`platform` selects the window backend; `toolkit` selects toolkit-specific
arguments (`"generic"` by default, `"qt"`, or `"electron"`). Native Wayland apps
do not receive Chromium flags. Electron repair profiles set the toolkit
automatically; other Electron applications should declare it explicitly.

Element Desktop is intentionally omitted from the catalog; this host uses the
web client instead.

By default, all enabled catalog apps are installed. To install only a subset,
set this in the host module (IDs are filenames without `.nix`, not desktop IDs):

```nix
local.nixgl.appSelection = [ "anki" "zotero" ];
```

`null` keeps all enabled apps; `[ ]` installs no catalog apps. The full inventory
remains available in either case.
This selector does not remove separate base packages or the Bitwarden module.

Custom package expressions belong in `packages/`, with source metadata in
`sources/`.

Karing is installed as a Fedora RPM outside Home Manager. Its subscriptions and
settings remain in `~/.local/share/com.nebula.karing`; `hmu` does not update it.

For WeChat 4.1.13.29 on x86_64 Linux, the nixpkgs archive redirects to an older
package. The compatibility overlay downloads from Tencent using nixpkgs' original
SHA-256. Other versions use the upstream recipe. The `wechat-source` check reads
the Debian package name and version without starting WeChat.

Zotero temporarily uses a hash-pinned official Linux bundle from
`packages/zotero.nix` / `sources/zotero.nix`: nixpkgs currently combines Zotero's
Gecko 140 build scripts with Firefox ESR 153, which fails during actor removal.
The official bundle keeps application and Gecko in sync without rolling back
the whole input or ignoring build/security checks. Revisit this local package
when nixpkgs supplies a matching runtime; it is intentionally not auto-updated
by the NVIDIA metadata refresher.

Gear Lever 3.4.7 and its dependencies, including DwarFS 0.15.10, come from
the exact `gearlever-nixpkgs` revision in `flake.nix`. `hmu` updates the main
package set, not this pin. The desktop entry and nixGL wrapper are still
managed normally. The pin also holds back security updates for this package
and its dependencies. To upgrade deliberately, change that revision, run
`nix flake lock`, then `nix build --no-link .#checks.x86_64-linux.gearlever`
and preview with `hms -n` before applying.

Tracy is built with its X11 backend to match the catalog policy. Its local
override adds the missing `<cstdint>` include required by GCC 16; the injection
is skipped automatically if an upstream release already supplies that header.
The X11 build declares its Xrandr/OpenGL dependencies explicitly, and all of
Tracy's sub-projects respect the Nix build parallelism limit. Its app-local
`XDG_SESSION_TYPE=x11` also stops GLFW from selecting Wayland automatically;
the hint is never exported to the whole desktop session.
Its build override lives in `packages/tracy.nix`, separate from runtime policy.

The catalog rejects duplicate desktop IDs, aliases (including within one app),
invalid launcher names/platforms/toolkits, and unknown selections. Render results
are shared between inventory and enabled outputs instead of recomputed.
Applications without compatibility evidence start as `unknown`, rather than
being silently labeled healthy. Wrapper flags and environment values are
shell-escaped; MIME handlers shared by several apps are combined instead of
overwriting one another.

The optional Plasma restart runs as a separate helper after desktop refresh;
its early exits cannot stop the parent activation, and dry runs cause no logs
or desktop restarts. There is no extra failed-service reset before the normal
Home Manager warning. Its sd-switch backend reports failures and resets their
state before reloading; this does not erase journal evidence or repair the
failed tasks, so an empty failure list is not a health check.

## Validation

One command runs every CI-safe tier (pure boundary tests + eval/build tests):

```bash
bash tests/ci.sh        # or: nix run .#test
nix run .#test -- --eval-only # generated-config checks + full eval, no home build
```

The generated-config tests share one public snapshot. Standalone scripts each
evaluate once. The helper tests run in a temporary checkout with a fake Nix
command, so they also work outside the configured home directory.
The full build runs in the final test tier.
The snapshot includes no account credentials or secret file contents.

The flake also wires real gates (note: no `--no-build`, or the check
derivations are instantiated but never run):

```bash
nix flake check --keep-going # report independent failures in one run
nix fmt                 # nixfmt over the tree (CI gates on the --check form)
```

For focused runs, the individual scripts still work (`bash tests/<name>.sh`),
and a broader lint pass is:

```bash
for script in tests/*.sh ops/*.sh; do bash -n "$script" || exit; done
shellcheck tests/*.sh ops/*.sh   # .shellcheckrc disables SC2016
nix build '.#homeConfigurations.mingshi.activationPackage' --no-link
```

The live-desktop diagnostics (`session-validation.sh` and
`session-launch-capture.sh`) need a running KDE Wayland session and are excluded
from `tests/ci.sh` and CI.

Validation snapshots and helper fixtures use isolated temporary directories and
are removed after tests. Live-desktop diagnostics and manual builds use the
hidden XDG state directory instead of creating a desktop folder. The shared
`ops/artifact-root.sh` helper defaults to `~/.local/state/home-manager`, respects
absolute `XDG_STATE_HOME` overrides, and ignores relative overrides. Diagnostics
write `session-validation/...` beneath it; `hmb` leaves `build/manual/result`.

## Desktop Integration

Home Manager owns the generated desktop entries, MIME associations, wrapper scripts,
and KDE cache refresh hooks. The active modules refresh the desktop database and KDE
service cache on activation, so normal changes should only require `hms`.

MIME preferences have two owners with separate files: `modules/desktop-mime.nix`
publishes HM's read-only defaults under the Nix profile's
`share/applications/mimeapps.list`, while `~/.config/mimeapps.list` remains a
writable user preference file. On first activation (or migration from HM's old
symlink), it is seeded from the generated defaults only if absent. Existing
files, foreign symlinks and subsequent GUI edits are never overwritten by this
module, even when reverting its defaults. New handlers can fall back through
`XDG_DATA_DIRS`; explicit user choices and Fedora's config-directory policies
take precedence. Changing a fallback in Nix does not reset a user's existing
choice: change that choice in KDE or with `xdg-mime` instead.
Generations from before this migration still manage read-only MIME symlinks and
may report a file conflict if you roll back to them; they cannot inherit the new
ownership policy retroactively.

`checks.x86_64-linux.hmu-regressions` builds and executes the real nixGL wrapper,
checks safe MIME initialization, and verifies default lookup and GUI-writable
overrides with isolated XDG directories. CI builds this check explicitly. This
catches dependency regressions without downgrading nixpkgs or allowing insecure
packages; it cannot guarantee compatibility with every future upstream update.

Desktop refresh only creates or repairs profile-owned symlinks and removes broken
links that point into that profile. It never deletes by app-name prefix or replaces
a user's regular file/foreign symlink; conflicts are reported and preserved.
Unchanged links remain untouched. Caches refresh when links or the resolved profile
change, and dry runs have no filesystem/cache effects.

Bitwarden auto-type is managed in `modules/bitwarden-autotype.nix`. It installs
`rbw`, plain `rofi-rbw`, `fuzzel`, `wl-clipboard`, `xdotool`, `ydotool`, and `pinentry-qt`;
plain `rofi-rbw` is intentional because the Wayland wrapper forces `wtype` while
this desktop uses `ydotool` for KDE Wayland typing. The `rbw` config lives OUT of
the repo and the Nix store: Home Manager creates an out-of-store symlink
`~/.config/rbw/config.json` -> `~/.secrets/rbw-config.json`, so your account email
and self-hosted server URL are never published. Create that file yourself (see
USAGE.md). The KDE global
shortcut `Ctrl+Alt+B` is bound to the generated `rofi-rbw-autotype.desktop`
launcher during activation and opens a small action menu: normal login,
same-page TOTP login, copy-only TOTP, type-only TOTP, and X11 fallback. Per-account
input order belongs in the Bitwarden item itself via a custom `_autotype` field;
for example, set `_autotype` to `username:tab:password:tab:totp` when that account
uses a one-page TOTP form. Direct shortcuts still exist for common fallback paths:
`Ctrl+Alt+O` runs the same-page TOTP sequence and `Ctrl+Alt+Shift+B` forces
`xdotool` for XWayland/X11 windows.

The menu uses the Home Manager-managed `~/.local/bin/rofi-rbw-menu` symlink so
KWin's cached desktop command stays valid when generations change. Activation
uses Fedora's KDE tools and recreates only the three Bitwarden shortcut
components through D-Bus, refreshing their cached launchers without restarting
the compositor.

The typing start delay is 1 second; rofi-rbw's CLI accepts integer seconds,
while its per-key delay is in milliseconds. The
`bitwarden-autotype-arguments` check parses the generated configuration and
launchers with rofi-rbw's own parser.

The rbw compatibility patch limits notification connection setup to 5 seconds.
A stalled notification service therefore cannot hold the vault state lock
indefinitely after a successful database sync.

WPS Office is no longer installed on this host. GUI applications belong in the
shared `apps/` catalog.
