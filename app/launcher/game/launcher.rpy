## The list of games, and starting one.
##
## A game is a directory with a game/ directory in it -- a Ren'Py game's
## base directory, as a PC download unpacks it. They are looked for in:
##
##   Documents/RenPy/games      the bundled games, and games copied in:
##                              iTunes' file sharing, a file manager
##   /var/mobile/Media/RenPy    on a jailbroken device, where any computer
##                              can put files (AFC: iFunBox, 3uTools...)
##
## A .zip of a game in Documents, Documents/RenPy or Media/RenPy (iTunes
## copies files more willingly than folders), in Documents/Inbox (where iOS
## puts what is opened in the app) or Documents/RenPy/incoming (the importer's)
## can be unpacked into Documents/RenPy/games from here. importer.rpy imports
## games in other ways.
##
## Starting one restarts Ren'Py in this process with that game
## (renpy/bootstrap.py, RENPY_IOS_SWITCH_GAME); leaving it (a swipe down at
## its main menu) comes back here.

init -10 python:
    import os
    import re
    import threading

    IOS_DATA = os.environ.get("RENPY_IOS_DATA", "")

    # Ren'Py's version, short: its full form (8.7.0.26121801+unofficial...)
    # runs into the header's right side on a phone.
    ios_version = "{}.{}.{}".format(*renpy.version_tuple[:3])

    def ios_log(text):
        try:
            import _renpy_ios
            _renpy_ios.log("launcher: " + text)
        except Exception:
            pass

    def ios_roots():
        return [
            os.path.join(IOS_DATA, "games"),
            "/var/mobile/Media/RenPy",
        ]

    def ios_zip_roots():
        return [
            os.path.dirname(IOS_DATA),
            os.path.join(os.path.dirname(IOS_DATA), "Inbox"),
            IOS_DATA,
            os.path.join(IOS_DATA, "incoming"),
            "/var/mobile/Media/RenPy",
        ]

    def ios_game_name(path):
        """config.name, as options.rpy defines it; the directory's name otherwise."""

        try:
            with open(os.path.join(path, "game", "options.rpy"), encoding="utf-8") as f:
                m = re.search(r'define\s+config\.name\s*=\s*(?:_\()?\s*(["\'])(.+?)\1', f.read())
                if m:
                    return m.group(2)
        except Exception:
            pass

        return os.path.basename(path)

    def ios_find_games():
        rv = [ ]
        seen = set()

        for root in ios_roots():
            try:
                names = sorted(os.listdir(root), key=lambda n: n.lower())
            except Exception:
                continue

            for n in names:
                if n.startswith("."):
                    continue
                path = os.path.join(root, n)
                if path in seen:
                    continue
                if os.path.isdir(os.path.join(path, "game")):
                    seen.add(path)
                    rv.append((ios_game_name(path), path))

        return rv

    def ios_find_zips():
        rv = [ ]
        for root in ios_zip_roots():
            try:
                names = sorted(os.listdir(root), key=lambda n: n.lower())
            except Exception:
                continue
            for n in names:
                if n.lower().endswith(".zip") and os.path.isfile(os.path.join(root, n)):
                    rv.append(os.path.join(root, n))
        return rv

    def ios_refresh():
        store.ios_notice = ""
        store.ios_games = ios_find_games()
        store.ios_zips = ios_find_zips()
        ios_video_start()
        renpy.restart_interaction()

    def ios_watch_zips():
        """A .zip opened in Ren'Py from another app appears by itself."""

        zips = ios_find_zips()
        if zips != store.ios_zips:
            store.ios_zips = zips
            renpy.restart_interaction()

    # Unpacking a .zip: on a thread, with the progress in ios_unpack_state,
    # into games/<the zip's name>. A zip whose files all sit in one folder
    # (Game-1.0-pc/game/...) is unpacked without that folder. The zip is
    # deleted once its game is unpacked: an old device has little room.

    ios_unpack_state = { "state" : "idle", "name" : "", "done" : 0, "total" : 0, "error" : "" }

    def ios_engine_file(rel):
        """
        What a PC release carries for its own engine -- renpy/, lib/ with
        Python for Windows, Linux and the Mac, the .exe -- and the app has
        its own of: not copied. rel is relative to the game's folder.
        """

        first = rel.replace("\\", "/").split("/", 1)[0]
        if "/" in rel.replace("\\", "/") and (first in ("renpy", "lib") or first.lower().endswith(".app")):
            return True
        if "/" not in rel and os.path.splitext(rel)[1].lower() in (".exe", ".sh", ".py", ".app"):
            return True
        return False

    def ios_part_path(dest):
        """Where a game is copied or unpacked to before it is whole."""
        return os.path.join(os.path.dirname(dest), "." + os.path.basename(dest) + ".part")

    def ios_keep_awake(busy):
        try:
            import _renpy_ios
            _renpy_ios.keep_awake(busy)
        except Exception:
            pass

    def ios_clean_parts():
        """Copies and unpackings an earlier run left unfinished."""
        import shutil

        root = ios_roots()[0]
        try:
            names = os.listdir(root)
        except Exception:
            return
        for n in names:
            if n.startswith(".") and n.endswith(".part"):
                ios_log("removing an unfinished copy, " + n)
                shutil.rmtree(os.path.join(root, n), ignore_errors=True)

    def ios_unpack_worker(zpath):
        import zipfile
        import shutil

        state = ios_unpack_state
        name = os.path.splitext(os.path.basename(zpath))[0]
        final = os.path.join(ios_roots()[0], name)
        dest = ios_part_path(final)
        state.update(state="unpacking", name=name, done=0, total=0, error="")
        ios_keep_awake(True)

        try:
            if os.path.exists(final):
                raise Exception("there is a game of that name already")
            if os.path.exists(dest):
                shutil.rmtree(dest)

            with zipfile.ZipFile(zpath) as z:
                infos = [ i for i in z.infolist() if not i.filename.startswith("__MACOSX/") ]

                # The folder all the files are in, if there is one.
                tops = { i.filename.split("/", 1)[0] for i in infos }
                strip = ""
                if len(tops) == 1 and all("/" in i.filename for i in infos):
                    strip = tops.pop() + "/"

                if not any(i.filename[len(strip):].startswith("game/") for i in infos):
                    raise Exception("there is no game folder in it")

                state["total"] = len(infos)
                for i in infos:
                    rel = i.filename[len(strip):]
                    if not rel or rel.startswith("/") or ".." in rel.split("/") or ios_engine_file(rel):
                        state["done"] += 1
                        continue
                    target = os.path.join(dest, rel)
                    if i.is_dir():
                        os.makedirs(target, exist_ok=True)
                    else:
                        os.makedirs(os.path.dirname(target), exist_ok=True)
                        with z.open(i) as src, open(target, "wb") as out:
                            shutil.copyfileobj(src, out, 1 << 20)
                    state["done"] += 1

            os.rename(dest, final)
            os.unlink(zpath)
            ios_log("unpacked " + zpath + " into " + final)
            state["state"] = "done"

        except Exception as e:
            ios_log("unpacking " + zpath + " failed: " + repr(e))
            state.update(state="failed", error=str(e))
            shutil.rmtree(dest, ignore_errors=True)

        finally:
            ios_keep_awake(False)

    def ios_unpack(zpath):
        if ios_unpack_state["state"] in ("unpacking", "copying"):
            return
        store.ios_notice = ""
        threading.Thread(target=ios_unpack_worker, args=(zpath,), daemon=True).start()
        renpy.restart_interaction()

    def ios_poll_unpack():
        state = ios_unpack_state["state"]
        if state in ("done", "failed") and store.ios_last_unpack in ("unpacking", "copying"):
            store.ios_games = ios_find_games()
            store.ios_zips = ios_find_zips()
            # The new game's movies, for the hardware.
            ios_video_start()
        store.ios_last_unpack = state
        renpy.restart_interaction()

    def ios_unpack_text():
        s = ios_unpack_state
        if s["state"] == "unpacking":
            return "Unpacking {}: {} of {} files...".format(s["name"], s["done"], s["total"])
        if s["state"] == "copying":
            return "Copying {}: {} of {} files...".format(s["name"], s["done"], s["total"])
        if s["state"] == "done":
            return "{} is ready.".format(s["name"])
        if s["state"] == "failed":
            return "{} could not be unpacked: {}".format(s["name"], s["error"])
        return ""

    # Removing: only a game in Documents/RenPy/games, the app's own copy --
    # not one in Media/RenPy, which is the player's own files. Its saves
    # (Documents/RenPy/saves) are kept, for when it comes back.

    def ios_removable(path):
        return os.path.dirname(os.path.normpath(path)) == os.path.normpath(ios_roots()[0])

    def ios_remove(name, path):
        import shutil

        if not ios_removable(path):
            return

        ios_log("removing " + path)
        ios_video_stop()
        shutil.rmtree(path, ignore_errors=True)

        if os.path.exists(path):
            store.ios_notice = "Some of {} could not be removed.".format(name)
        else:
            store.ios_notice = "{} is removed.".format(name)

        # A game that came with the app would be copied in again at the next
        # start, unless its name is in games/.removed.
        folder = os.path.basename(path)
        # config.renpy_base is the app's bundle, where renpy.py is.
        if os.path.isdir(os.path.join(config.renpy_base, "games", folder)):
            with open(os.path.join(ios_roots()[0], ".removed"), "a", encoding="utf-8") as f:
                f.write(folder + "\n")

        # Its movies' H.264 copies go with it.
        shutil.rmtree(ios_video_cache(path), ignore_errors=True)

        store.ios_games = ios_find_games()
        ios_video_start()
        renpy.restart_interaction()

    # The port's channel, from the launcher's header.
    IOS_CHANNEL = "https://t.me/cmplog"

    def ios_test_start():
        """
        Testing: RENPY_IOS_TEST_START (a directory under Documents/RenPy/games)
        starts that game a moment after the launcher is up, as a tap on it
        would. See ios_main.py for setting it from a computer (env.txt).
        """

        name = os.environ.pop("RENPY_IOS_TEST_START", None)
        if name:
            ios_start(os.path.join(ios_roots()[0], name))

    def ios_test_import():
        """
        Testing: RENPY_IOS_TEST_IMPORT=wifi opens the import screen with the
        Wi-Fi page served, =browse the file browser, =copy:PATH copies the
        game's folder at PATH in, as the browser's button does.
        """

        how = os.environ.pop("RENPY_IOS_TEST_IMPORT", "")
        renpy.show_screen("ios_import")
        if how == "wifi":
            ios_wifi_start()
        elif how == "browse":
            ios_browse_open()
        elif how.startswith("copy:"):
            ios_copy(how[5:])

    def ios_start(path):
        ios_log("starting " + path)
        ios_wifi_stop()
        ios_video_stop()
        os.environ["RENPY_IOS_SWITCH_GAME"] = path
        renpy.utter_restart()

default ios_parts_cleaned = ios_clean_parts()
default ios_games = ios_find_games()
default ios_zips = ios_find_zips()
default ios_last_unpack = "idle"
default ios_notice = ""

style ios_text is default:
    color "#ffffff"
    size 30

style ios_small is ios_text:
    color "#9aa6c6"
    size 20

style ios_button is default:
    background Solid("#26314f")
    hover_background Solid("#3b4b78")
    padding (30, 14)
    xfill True

style ios_tool is default:
    background Solid("#2c3a5e")
    hover_background Solid("#41558a")
    padding (28, 12)

style ios_remove is default:
    background Solid("#4a2a36")
    hover_background Solid("#74394a")
    padding (24, 0)
    yfill True

style ios_saves_button is ios_remove:
    background Solid("#33426b")
    hover_background Solid("#465a92")

style ios_dialog is default:
    background Solid("#26314f")
    padding (40, 30)
    xalign 0.5
    yalign 0.5
    xmaximum 820

screen ios_launcher():
    add Solid("#1b2337")

    if "RENPY_IOS_TEST_START" in os.environ:
        timer 1.0 action Function(ios_test_start)

    if "RENPY_IOS_TEST_IMPORT" in os.environ:
        timer 1.0 action Function(ios_test_import)

    if ios_unpack_state["state"] in ("unpacking", "copying") or ios_last_unpack != ios_unpack_state["state"]:
        timer 0.5 repeat True action Function(ios_poll_unpack)

    timer 3.0 repeat True action Function(ios_watch_zips)

    # The movies being prepared: their progress in the game's row.
    if ios_video["running"]:
        timer 1.0 repeat True action Function(renpy.restart_interaction)

    vbox:
        xfill True
        yfill True

        frame:
            xfill True
            background Solid("#2c3a5e")
            padding (30, 12)

            fixed:
                xfill True
                ysize 50

                hbox:
                    spacing 18
                    yalign 0.5
                    text "Ren'Py" style "ios_text" size 36 bold True
                    text "iOS · [ios_version]" style "ios_small" yalign 0.8

                # The port's author and channel; a tap opens the channel.
                textbutton "Port by Computershik · t.me/cmplog":
                    xalign 1.0
                    yalign 0.5
                    padding (12, 6)
                    background None
                    hover_background Solid("#41558a")
                    text_style "ios_small"
                    text_color "#c9d4f0"
                    text_hover_color "#ffffff"
                    action OpenURL(IOS_CHANNEL)

        viewport:
            draggable True
            mousewheel True
            yfill True
            ysize 470

            vbox:
                xfill True
                spacing 6

                for name, path in ios_games:

                    # The row is the game's button; Saves and Remove sit over
                    # its right end, as tall as the row (fit_first).
                    fixed:
                        fit_first True

                        button:
                            style "ios_button"
                            right_padding (300 if ios_removable(path) else 160)
                            action Function(ios_start, path)

                            vbox:
                                text name style "ios_text" substitute False
                                text path style "ios_small" substitute False
                                $ ios_vt = ios_video_text(path)
                                if ios_vt:
                                    text ios_vt style "ios_small" color "#ffd27f" substitute False

                        hbox:
                            xalign 1.0
                            spacing 4

                            textbutton "Saves":
                                style "ios_saves_button"
                                text_style "ios_small"
                                text_color "#c9d4f0"
                                text_yalign 0.5
                                action Show("ios_saves", name=name, path=path)

                            if ios_removable(path):
                                textbutton "Remove":
                                    style "ios_remove"
                                    text_style "ios_small"
                                    text_color "#f0c8d0"
                                    text_yalign 0.5
                                    action Show("ios_confirm_remove", name=name, path=path)

                for zpath in ios_zips:
                    textbutton ("Unpack " + os.path.basename(zpath)):
                        style "ios_button"
                        text_style "ios_small"
                        text_color "#ffd27f"
                        sensitive (ios_unpack_state["state"] not in ("unpacking", "copying"))
                        action Function(ios_unpack, zpath)

                if ios_notice:
                    text ios_notice:
                        style "ios_small"
                        substitute False
                        xpos 30

                if ios_unpack_text():
                    text ios_unpack_text():
                        style "ios_small"
                        substitute False
                        color "#ffd27f"
                        xpos 30

                if not ios_games and not ios_zips:
                    text "No games yet. Import one -- a game's folder, the one with game in it, or a .zip of it.":
                        style "ios_small"
                        xalign 0.5
                        text_align 0.5
                        xmaximum 860
                        yoffset 40

        hbox:
            xalign 0.5
            yalign 1.0
            spacing 20

            textbutton "Import a game...":
                style "ios_tool"
                text_style "ios_text"
                action Show("ios_import")

            textbutton "Refresh":
                style "ios_tool"
                text_style "ios_text"
                action Function(ios_refresh)

screen ios_confirm_remove(name, path):
    modal True
    zorder 200

    add Solid("#000000b0")

    frame:
        style "ios_dialog"

        vbox:
            spacing 24

            text ("Remove " + name + " from the device?"):
                style "ios_text"
                substitute False
                text_align 0.5
                xalign 0.5

            text "Its saves are kept, and come back if the game is copied in again.":
                style "ios_small"
                text_align 0.5
                xalign 0.5

            hbox:
                xalign 0.5
                spacing 40

                textbutton "Remove":
                    style "ios_tool"
                    text_style "ios_text"
                    action [ Hide("ios_confirm_remove"), Function(ios_remove, name, path) ]

                textbutton "Cancel":
                    style "ios_tool"
                    text_style "ios_text"
                    action Hide("ios_confirm_remove")

# The main menu is the launcher. (A game made from Ren'Py's template shows its
# main_menu screen through the GUI's layout; this one has no template.)
label main_menu:
    call screen ios_launcher
    return

label start:
    return
