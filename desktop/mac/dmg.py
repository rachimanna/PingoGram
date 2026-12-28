"""How the window of PingoGram.dmg looks, for dmgbuild: -D app=<PingoGram.app> -D art=<folder of the pictures>."""
from pathlib import Path

application = defines["app"]  # noqa: F821, dmgbuild gives it
art = Path(defines["art"])  # noqa: F821

format = "ULFO"  # Opens from macOS 10.11 on.
filesystem = "HFS+"
files = [application]
symlinks = {"Applications": "/Applications"}
background = str(art / "back.png")  # back@2x.png is taken with it.
icon = application + "/Contents/Resources/Icon.icns"
window_rect = ((240, 180), (640, 460))
default_view = "icon-view"
show_toolbar = show_status_bar = show_pathbar = show_sidebar = show_tab_view = False
icon_size = 128
text_size = 13
icon_locations = {"PingoGram.app": (170, 200), "Applications": (470, 200)}
