## Ren'Py for iOS: the launcher, a Ren'Py game of its own that lists the
## games on the device and starts the one tapped.

define config.name = "Ren'Py"
define config.version = "ios"
define config.save_directory = "renpy-ios-launcher"
## 640 high, as wide as the device's screen is for that height (960 on an
## iPhone 4, 1136 on an iPhone 5, 853 on an iPad), so that the launcher fills
## the screen (RENPY_IOS_SCREEN, from the shell).
init -1 python:
    import os
    try:
        _ios_w, _ios_h = (float(v) for v in os.environ["RENPY_IOS_SCREEN"].split("x"))
        config.screen_width = int(round(640 * _ios_w / _ios_h))
    except Exception:
        config.screen_width = 960

define config.screen_height = 640
define config.has_sound = False
define config.has_music = False
define config.has_voice = False
define config.window_title = "Ren'Py"

## No saving, loading or rollback: there is nothing to come back to.
define config.rollback_enabled = False
define config.has_autosave = False
define config.autosave_on_quit = False
define _game_menu_screen = None
