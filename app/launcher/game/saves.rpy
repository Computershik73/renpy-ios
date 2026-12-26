## A game's saves, and clearing them.
##
## A game saves to Documents/RenPy/saves/<its config.save_directory>, and
## Ren'Py keeps copies in sync/ there and in the game's own game/saves: a save
## deleted in one of them only would come back from another.
##
## Where the game was left (_reload-1) is saved as the app leaves the screen,
## and loaded by itself at the next start. Saved at a moment that ends in an
## error, it brings the game back to the error at every start, which is what
## this is for first of all.

init -10 python:
    import json
    import time
    import zlib

    IOS_SAVES = os.path.join(IOS_DATA, "saves")

    def ios_saves_name(path):
        """
        The name of the directory in Documents/RenPy/saves the game at path
        saves to, or None when it isn't known. The engine notes it when the
        game starts (renpy.py, remember_saves); before that, it is looked for
        in options.rpy and options.rpyc.
        """

        try:
            with open(os.path.join(IOS_SAVES, "games.json"), encoding="utf-8") as f:
                name = json.load(f).get(os.path.abspath(path))
                if name:
                    return name
        except Exception:
            pass

        try:
            with open(os.path.join(path, "game", "options.rpy"), encoding="utf-8") as f:
                m = re.search(r"""^\s*(?:define\s+)?config\.save_directory\s*=\s*(["'])(.+?)\1""", f.read(), re.M)
                if m:
                    return m.group(2)
        except Exception:
            pass

        # Compiled: the statement's variable and, a few bytes on, its
        # expression, a string in quotes.
        try:
            with open(os.path.join(path, "game", "options.rpyc"), "rb") as f:
                data = f.read()
            start, length = (int.from_bytes(data[i:i + 4], "little") for i in (14, 18))
            m = re.search(rb"""save_directory.{0,300}?(["'])([\w .+()\[\]!&,'-]+)\1""", zlib.decompress(data[start:start + length]), re.S)
            if data.startswith(b"RENPY RPC2") and m:
                name = m.group(2).decode("utf-8")
                if os.path.isdir(os.path.join(IOS_SAVES, name)):
                    return name
        except Exception:
            pass

        # What a game that says nothing saves to.
        name = os.path.basename(os.path.normpath(path))
        if os.path.isdir(os.path.join(IOS_SAVES, name)):
            return name

        return None

    def ios_saves_dirs(path):
        """The directories the game's saves are in."""

        rv = [ os.path.join(path, "game", "saves") ]

        name = ios_saves_name(path)
        if name:
            root = os.path.normpath(os.path.join(IOS_SAVES, name))
            # Not saves/ itself, nor anything outside it.
            if root.startswith(os.path.normpath(IOS_SAVES) + os.sep):
                rv += [ root, os.path.join(root, "sync") ]

        return rv

    def ios_saves_kind(fn):
        if fn in ("persistent", "persistent.new"):
            return "persistent"
        if not fn.endswith(".save"):
            return None
        if fn.startswith("_reload-1-"):
            return "resume"
        if fn.startswith("_"):
            # Ren'Py's own, which nothing loads by itself: _reload-2, the one
            # a start has used already, and _tracesave-1, made at an error.
            return "own"
        if fn.startswith("auto-"):
            return "auto"
        return "player"

    def ios_saves_files(path):
        """{kind: [(file, time)]}"""

        rv = { }
        for d in ios_saves_dirs(path):
            try:
                names = os.listdir(d)
            except Exception:
                continue
            for fn in names:
                kind = ios_saves_kind(fn)
                full = os.path.join(d, fn)
                if kind and os.path.isfile(full):
                    rv.setdefault(kind, [ ]).append((full, os.path.getmtime(full)))
        return rv

    IOS_SAVES_KINDS = [
        ("resume", "Where it was left", "Loaded by itself at the next start. Delete it if the game starts with an error."),
        ("auto", "Autosaves", ""),
        ("player", "Saves", ""),
        ("persistent", "Settings and progress", "What the game remembers between plays: settings, endings seen, the gallery."),
    ]

    def ios_saves_rows(path):
        """[(kind, title, text, whether there is any)] for the screen."""

        files = ios_saves_files(path)
        rv = [ ]

        for kind, title, about in IOS_SAVES_KINDS:
            found = files.get(kind, [ ])
            if not found:
                rv.append((kind, title, "None.", False))
                continue

            when = time.strftime("%Y-%m-%d %H:%M", time.localtime(max(t for f, t in found)))
            if kind in ("auto", "player"):
                # A save is a file in each of the places.
                about = "{}, the last of {}".format(len({ os.path.basename(f) for f, t in found }), when)
            else:
                about = "{}. {}".format(when, about)
            rv.append((kind, title, about, True))

        return rv

    def ios_saves_delete(path, kind):
        kinds = (kind, "own") if kind in ("resume", "auto") else (kind,)
        files = ios_saves_files(path)
        failed = 0

        for k in kinds:
            for full, t in files.get(k, [ ]):
                try:
                    os.unlink(full)
                    ios_log("deleted " + full)
                except Exception as e:
                    failed += 1
                    ios_log("deleting " + full + " failed: " + repr(e))

        store.ios_saves_error = "Some of it could not be deleted." if failed else ""
        renpy.restart_interaction()

default ios_saves_error = ""

screen ios_saves(name, path):
    modal True
    zorder 200

    # What the player made is asked about once more: the kind asked about.
    default sure = None

    add Solid("#000000b0")

    frame:
        style "ios_dialog"
        padding (30, 24)

        vbox:
            spacing 14
            xsize 760

            text ("Saves of " + name):
                style "ios_text"
                substitute False

            for kind, title, about, there in ios_saves_rows(path):
                fixed:
                    ysize 84

                    vbox:
                        yalign 0.5
                        xsize 560
                        text title style "ios_text" size 26 color ("#ffffff" if there else "#7a86a6")
                        text about style "ios_small" substitute False

                    if there:
                        textbutton ("Really?" if sure == kind else "Delete"):
                            style "ios_remove"
                            text_style "ios_small"
                            text_color "#f0c8d0"
                            text_align 0.5
                            text_xalign 0.5
                            text_yalign 0.5
                            xalign 1.0
                            xsize 150
                            if kind in ("player", "persistent") and sure != kind:
                                action SetScreenVariable("sure", kind)
                            else:
                                action [ SetScreenVariable("sure", None), Function(ios_saves_delete, path, kind) ]

            if ios_saves_name(path) is None:
                text "Start the game once: then it is known where it saves.":
                    style "ios_small"
                    color "#ffd27f"

            if ios_saves_error:
                text ios_saves_error style "ios_small" color "#ffd27f"

            textbutton "Close":
                style "ios_tool"
                text_style "ios_text"
                xalign 0.5
                action [ SetVariable("ios_saves_error", ""), Hide("ios_saves") ]
