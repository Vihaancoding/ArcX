# dmgbuild settings for the ArcX installer window.
#
#   dmgbuild -s dmg/settings.py -D app=path/to/ArcX.app -D background=dmg/background.tiff \
#            -D icon=path/to/AppIcon.icns "ArcX 1.0.2" ArcX-1.0.2.dmg
#
# `defines` is provided by dmgbuild. The artwork is in dmg/background.html; icon positions here
# must stay in step with its two "wells" (x = 170 and x = 490, y = 185).
import os

application = defines.get("app", "ArcX.app")  # noqa: F821
appname = os.path.basename(application)

format = "UDZO"
files = [application, ("dmg/Open ArcX First.command", "Open ArcX First.command")]  # paths are relative to the repo root
symlinks = {"Applications": "/Applications"}

background = defines.get("background", "dmg/background.tiff")  # noqa: F821

# The volume icon is the app's own icon, when the build produced one.
_icon = defines.get("icon", "")  # noqa: F821
if _icon and os.path.exists(_icon):
    icon = _icon

# A plain icon-view window: no toolbar, sidebar, status bar or path bar.
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
window_rect = ((200, 120), (660, 520))

icon_size = 128
text_size = 13
label_pos = "bottom"
arrange_by = None
icon_locations = {
    appname: (170, 185),
    "Applications": (490, 185),
    "Open ArcX First.command": (330, 405),
}
