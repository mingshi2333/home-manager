{
  repoRoot ? ../.,
}:

let
  flake = builtins.getFlake "path:${toString repoRoot}";
  home = flake.homeConfigurations.mingshi;
  pkgs = home.pkgs;
  policy = home.config.local.nixgl.compatibilityPolicies.wechat;
  fontConfig =
    if policy.extraEnv ? FONTCONFIG_FILE then
      policy.extraEnv.FONTCONFIG_FILE
    else
      throw "wechat wrapper does not export a sandbox-visible FONTCONFIG_FILE";
in
pkgs.runCommand "wechat-font-fallback-boundary"
  {
    nativeBuildInputs = [ pkgs.fontconfig ];
  }
  ''
    export XDG_CACHE_HOME="$TMPDIR/cache"
    export XDG_CONFIG_HOME="$TMPDIR/config"
    export XDG_DATA_HOME="$TMPDIR/data"
    export XDG_DATA_DIRS="$TMPDIR/data-dirs"
    export FONTCONFIG_FILE=${pkgs.lib.escapeShellArg fontConfig}
    mkdir -p "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME/fonts" "$XDG_DATA_DIRS"
    ln -s ${pkgs.dejavu_fonts.minimal}/share/fonts/truetype/DejaVuSans.ttf \
      "$XDG_DATA_HOME/fonts/DejaVuSans.ttf"

    zh_family=$(fc-match -f '%{family[0]}' 'sans-serif:lang=zh-cn:charset=4e2d')
    zh_file=$(fc-match -f '%{file}' 'sans-serif:lang=zh-cn:charset=4e2d')
    if [[ "$zh_family" != "Noto Sans CJK SC" ]]; then
      echo "expected Noto Sans CJK SC for U+4E2D, got $zh_family ($zh_file)" >&2
      exit 1
    fi
    case "$zh_file" in
      ${pkgs.noto-fonts-cjk-sans}/*) ;;
      *)
        echo "expected U+4E2D font inside the Nix CJK package, got $zh_file" >&2
        exit 1
        ;;
    esac

    untagged_zh_family=$(fc-match -f '%{family[0]}' 'sans-serif:charset=4e2d')
    untagged_zh_file=$(fc-match -f '%{file}' 'sans-serif:charset=4e2d')
    if [[ "$untagged_zh_family" != "Noto Sans CJK SC" ]]; then
      echo "expected locale-independent SC fallback for U+4E2D, got $untagged_zh_family ($untagged_zh_file)" >&2
      exit 1
    fi
    case "$untagged_zh_file" in
      ${pkgs.noto-fonts-cjk-sans}/*) ;;
      *)
        echo "expected locale-independent U+4E2D fallback inside the Nix CJK package, got $untagged_zh_file" >&2
        exit 1
        ;;
    esac

    emoji_family=$(fc-match -f '%{family[0]}' 'emoji:charset=1f600')
    emoji_file=$(fc-match -f '%{file}' 'emoji:charset=1f600')
    if [[ "$emoji_family" != "Noto Color Emoji" ]]; then
      echo "expected Noto Color Emoji for U+1F600, got $emoji_family ($emoji_file)" >&2
      exit 1
    fi
    case "$emoji_file" in
      ${pkgs.noto-fonts-color-emoji}/*) ;;
      *)
        echo "expected U+1F600 font inside the Nix emoji package, got $emoji_file" >&2
        exit 1
        ;;
    esac

    sans_emoji_family=$(fc-match -f '%{family[0]}' 'sans-serif:charset=1f600')
    sans_emoji_file=$(fc-match -f '%{file}' 'sans-serif:charset=1f600')
    if [[ "$sans_emoji_family" != "Noto Color Emoji" ]]; then
      echo "expected Color Emoji to outrank a user DejaVu fallback, got $sans_emoji_family ($sans_emoji_file)" >&2
      exit 1
    fi
    case "$sans_emoji_file" in
      ${pkgs.noto-fonts-color-emoji}/*) ;;
      *)
        echo "expected generic U+1F600 fallback inside the Nix emoji package, got $sans_emoji_file" >&2
        exit 1
        ;;
    esac

    touch "$out"
  ''
