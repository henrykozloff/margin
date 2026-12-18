# The window that opens with Margin's .dmg, for dmgbuild (see make-dmg.sh, which passes the
# app as -D app=<path> and the page behind it as -D background=<path>). The window size and
# the two icon spots match the page that dmg-background.swift draws.

import os.path

application = defines["app"]
appname = os.path.basename(application)

format = "UDZO"
filesystem = "HFS+"

# The app goes in untouched: hiding its extension would add Finder info to the bundle, which
# a strict signature check rejects. Finder leaves ".app" off by default anyway.
files = [application]
symlinks = {"Applications": "/Applications"}

# While it's mounted, the disk shows Margin's icon.
icon = os.path.join(application, "Contents", "Resources", "AppIcon.icns")

# background@2x.png beside the background is picked up too, for Retina screens. The page is
# 660 by 420 points; Finder counts the title bar in the window's height, and it's 32 points
# on macOS 26 (28 before), so the window is 452 tall. The image runs on in plain paper below
# the page, so a shorter title bar shows a little more paper rather than a gap.
background = defines["background"]
window_rect = ((200, 140), (660, 452))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False
arrange_by = None
label_pos = "bottom"
icon_size = 128
text_size = 13
icon_locations = {appname: (180, 214), "Applications": (480, 214)}
