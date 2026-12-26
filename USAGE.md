# Home Manager Usage

## Daily Workflow

Apply local changes:

```bash
hms
```

Update flake inputs and apply the result:

```bash
hmu
```

Roll back one generation:

```bash
hmr
```

Build and inspect the activation package without writing `result` in the repo:

```bash
hmb
```

Clean old generations and optimise the Nix store:

```bash
hmgc
```

## What The Aliases Do

`hms` changes into `~/.config/home-manager` and applies the current lock file and
source pins. It does not fetch new versions or rewrite metadata. It runs:

```bash
nix run .#home-manager -- switch --flake .
```

`hmu` updates all flake inputs (including Gear Lever via main `nixpkgs`),
refreshes NVIDIA driver and Zotero release metadata (`nix run .#update`), and
then switches. Use it deliberately when you want new versions.
If the switch fails, the wrapper preserves its exit status and suggests `hms -n`
so you can retry the same inputs.

For a safe preview of local configuration changes, use `hms -n`. `hmu` does not
accept options and rejects `-n`/`--dry-run` before any update runs.

For a Fedora NVIDIA driver upgrade or a Zotero release check without updating
flake inputs, refresh the metadata explicitly:

```bash
nix run .#update
git diff
hms
```

The refresher never switches, does not rewrite unchanged source pins, and
preserves the old pin if downloading or validation fails. Both
`nvidia/driver.json` and `sources/zotero.json` are refreshed automatically by
this command (and therefore also by `hmu`).

NVIDIA downloads track the running kernel module's exact version. If the desktop
`XFree86` URL returns HTTP 404, the refresher uses NVIDIA's official data center
(`tesla`) channel. nixGL supports both URLs with the pinned hash, so CUDA-repository
driver releases can use matching libraries without substituting an older driver.

`hmr` uses the flake-locked Home Manager package to roll back the previous generation.

`hmb` builds the local flake from `${XDG_STATE_HOME:-~/.local/state}/home-manager/build/manual`
and leaves the `result` link there. It never creates a desktop folder.
The old successful link survives a failed build. A regular file named `result`
is preserved and reported as a conflict instead of being deleted.

`hmgc` removes old user profile generations, expires Home Manager generations older
than three days, runs `nix-collect-garbage`, and finishes with `nix-store --optimise`.

## Adding Applications

Add regular nixGL GUI apps by creating `apps/<name>.nix`:

```nix
{ pkgs, standardApp, ... }:

standardApp {
  pkg = pkgs.myapp;
  platform = "wayland";
  categories = [ "Utility" ];
};
```

Use `customApp` only when the app needs a custom launcher, special desktop entry, or
non-standard command wiring.
Desktop entries default to the `nix` subdirectory inside the XDG download
directory. Use `workingDirectory` only when a GUI app should override that default
or `null` to omit `Path=`.

Put custom package expressions under `packages/` and keep their source metadata under
`sources/`.

For an Electron app, add `toolkit = "electron";` (repair profiles already do this).
For a Qt app that explicitly uses native Wayland, add `toolkit = "qt";`. Other
Wayland applications do not receive Electron-specific arguments.

To choose a smaller catalog, set `local.nixgl.appSelection` in the host module
using filenames without `.nix`, for example `[ "anki" "zotero" ]`.
The default `null` retains the current catalog; no apps are removed by this change.

## Validation Before Applying

```bash
nix run .#test -- --eval-only # quick config checks, no full home build or switch
nix run .#test               # all sandboxed checks and full home build, no switch
hms -n                      # preview activation
hms                         # apply the verified local configuration
```

Tests share a single configuration snapshot and never run garbage collection.
They do not launch GUI apps or touch the password-manager account file.
Desktop refresh preserves user-created launchers and foreign symlinks; a reported
conflict means your local launcher still takes priority, not that it was deleted.

## Bitwarden Auto-Type

Home Manager installs the KDE Wayland path through `rbw`, plain `rofi-rbw`,
`fuzzel`, `wl-clipboard`, `xdotool`, `ydotool`, and `pinentry-qt`. It owns
`~/.config/rofi-rbw.rc`, and it owns only the *symlink*
`~/.config/rbw/config.json` -> `~/.secrets/rbw-config.json` (out-of-store) — never
the config contents.

Create the real config at `~/.secrets/rbw-config.json` (never inside the repo, so
your email and self-hosted server URL stay unpublished):

```json
{
  "email": "your-email@example.com",
  "base_url": "https://your-vaultwarden.example.com"
}
```

Then apply and unlock:

```bash
hms
rbw sync
rbw unlock
rbw ls
```

Home Manager binds one shortcut to remember:

```text
Ctrl + Alt + B -> Bitwarden action menu
```

The menu has these actions:

```text
Login - username/password
Login + TOTP - same page
Copy TOTP - paste yourself
Type TOTP - current field
X11 Login - fallback
```

`rofi-rbw` does not inspect the target page. If an account needs a remembered
typing order, add a custom Bitwarden field on that item:

```text
_autotype = username:tab:password:tab:totp
```

Use `_autotype = username:tab:password` for normal one-page login forms and
`_autotype = username:tab:password:tab:totp:enter` only when pressing Enter is
safe for that account. Two-step TOTP pages should leave TOTP out of `_autotype`;
after password auto-type, paste the copied TOTP into the second page.

Direct fallback shortcuts still exist, but they are optional:

```text
Ctrl + Alt + O -> username, password, and same-page TOTP
Ctrl + Alt + Shift + B -> xdotool fallback for XWayland/X11 apps
```

## Troubleshooting

If `hmu` updates the lock file but the build fails, do not update the inputs
again to diagnose it. Look for the first failed package, not the later
`home-manager-generation` dependency error. Pass the failing `.drv` path from
the error to `nix log` to read its build output. After fixing the package,
`hms -n` builds and previews the same locked configuration; `hms` applies it.

To check the rbw patch and WeChat download together without switching, run

```bash
nix build --keep-going --no-link \
  .#checks.x86_64-linux.rbw-notification-timeout \
  .#checks.x86_64-linux.wechat-source
```

If a download fails its hash check, verify the package version and source before
changing any pin. Tencent's Linux download URL can change contents across releases.

If a switch fails, build the activation package first:

```bash
nix build '.#homeConfigurations.mingshi.activationPackage' --no-link
```

If desktop entries do not appear after a switch, refresh KDE caches manually:

```bash
update-desktop-database ~/.local/share/applications
kbuildsycoca6
```

If a GUI app fails to launch, check the user journal:

```bash
journalctl --user -xe
```

## Local Output Directory

Repository tests and manual diagnostics should keep generated logs and `result`
links outside `~/.config/home-manager`. By default, the helper scripts use the XDG
state directory under `home-manager/` (`~/.local/state/home-manager` when
`XDG_STATE_HOME` is unset). Relative XDG paths are ignored. Session diagnostics
use this same hidden directory; no default helper writes to the desktop.

For a manual Home Manager build that leaves a browsable `result` link:

```bash
mkdir -p "${XDG_STATE_HOME:-$HOME/.local/state}/home-manager/build/manual"
cd "${XDG_STATE_HOME:-$HOME/.local/state}/home-manager/build/manual"
nix run ~/.config/home-manager#home-manager -- build --flake ~/.config/home-manager
```

## Notes

- `hmu` can bring in broad upstream changes through `flake.lock`; use it deliberately.
- `hmgc` deletes unreferenced store paths but keeps anything still reachable from live
  generations.
- Qt apps that are unstable under native Wayland can be forced through XWayland by
  setting the app catalog platform to `xcb`.
