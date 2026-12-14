{ pkgs, activation }:
let
  systemctl = pkgs.writeShellScriptBin "systemctl" ''
    case "$*" in
      '--user list-units --type=service')
        printf 'plasma-plasmashell.service loaded active running\n'
        ;;
      '--user restart plasma-plasmashell.service')
        printf '%s\n' "$*" >> "$HM_PLASMA_TRACE"
        ;;
      *) exit 1 ;;
    esac
  '';
in
pkgs.runCommand "check-activation-safety" { } ''
  export HOME="$TMPDIR/normal"
  mkdir -p "$HOME"
  export HM_PLASMA_RESTART=0
  run() { "$@"; }
  # A helper's successful early exit must not end this parent activation.
  ${activation}
  test -f "$HOME/.cache/hm-restart-plasma.log"

  # Exercise the explicit-restart branch without touching any real desktop.
  export PATH="${systemctl}/bin:$PATH"
  export HM_PLASMA_TRACE="$TMPDIR/restart-trace"
  export HM_PLASMA_RESTART=1
  ${activation}
  grep -Fx -- '--user restart plasma-plasmashell.service' "$HM_PLASMA_TRACE"

  # In a dry run the helper must not create logs or restart anything.
  export HOME="$TMPDIR/dry-run"
  mkdir -p "$HOME"
  run() { :; }
  ${activation}
  test ! -e "$HOME/.cache"
  test "$(wc -l < "$HM_PLASMA_TRACE")" -eq 1
  touch "$out"
''
