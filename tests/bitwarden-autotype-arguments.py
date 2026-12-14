import configparser
import os
from pathlib import Path
import shlex

from rofi_rbw.argument_parsing import parse_arguments


# Parse the generated production configuration without opening a vault or a UI.
default = parse_arguments([])
assert (default.selector, default.clipboarder, default.typer) == (
    "fuzzel",
    "wl-copy",
    "ydotool",
)
assert (default.start_delay, default.key_delay) == (1, 20)

applications = Path(os.environ["XDG_DATA_HOME"]) / "applications"
for filename, expected in (
    ("rofi-rbw-autotype-xwayland.desktop", ("xdotool", 1, 10)),
    ("rofi-rbw-autotype-totp.desktop", ("ydotool", 1, 20)),
):
    desktop = configparser.ConfigParser(interpolation=None)
    desktop.read(applications / filename)
    command = shlex.split(desktop["Desktop Entry"]["Exec"])
    parsed = parse_arguments(command[1:])
    assert (parsed.typer, parsed.start_delay, parsed.key_delay) == expected, filename

print("Bitwarden production config and launcher arguments parse correctly")
