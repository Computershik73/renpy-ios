"""Ren'Py on iOS 5 and later: from the shell to renpy.py.

The shell (shell.m) starts the interpreter and calls run() here. It gets the
writable copies ready, picks the game, and runs Ren'Py's own launcher
script, renpy.py, as Ren'Py's other platforms do -- renpy-w10m's
w10m_main.py, for iOS.

The app's bundle is read-only. Ren'Py writes next to its scripts -- compiled
.rpyc files, the bytecode cache, the shader cache -- so renpy/common, the
launcher and the games that come with the app are copied into the data
directory (Documents/RenPy), once per app version, and run from there.

Which game: the launcher (app/launcher, copied to <data>/launcher), a small
Ren'Py game that lists the games and starts the one tapped in this same
process (renpy/bootstrap.py). For testing, <data>/env.txt holds NAME=value
lines put into the environment: RENPY_IOS_GAME=tutorial starts that game
instead of the launcher.
"""

import os
import shutil
import sys
import time

import _renpy_ios

BUNDLE = _renpy_ios.bundle
DATA = _renpy_ios.data
VERSION = _renpy_ios.version


def log(*args):
    _renpy_ios.log("ios_main: " + " ".join(str(a) for a in args))


class LiveLog:
    """
    sys.stdout and sys.stderr, and through RENPY_LOG_TO_STDOUT Ren'Py's own
    log: <data>/log.txt, appended to a line at a time, so that it can be read
    while the game runs. It keeps no open file: Ren'Py keeps sys.stdout in
    renpy.log, and pickles its modules' variables (renpy.backup), which a
    file object would stop.
    """

    encoding = "utf-8"
    errors = "replace"

    def __init__(self, path):
        self.path = path
        self.buffer = ""
        with open(path, "w", encoding="utf-8"):
            pass

    def write(self, s):
        if not isinstance(s, str):
            s = str(s, "utf-8", "replace")
        self.buffer += s
        if "\n" in self.buffer:
            lines, _, self.buffer = self.buffer.rpartition("\n")
            t = time.time()
            stamp = time.strftime("%H:%M:%S", time.localtime(t)) + ".%03d " % (int(t * 1000) % 1000)
            try:
                with open(self.path, "a", encoding="utf-8", errors="replace") as f:
                    f.write("".join(stamp + l + "\n" for l in lines.split("\n")))
            except OSError:
                pass
        return len(s)

    def flush(self):
        pass

    def isatty(self):
        return False

    def writable(self):
        return True

    def fileno(self):
        import io

        raise io.UnsupportedOperation("fileno")


def sync(src, dst):
    """
    Copies the tree src to dst unless dst is a copy of this app version's
    src already. Files Ren'Py made there (.rpyc, caches) are kept when the
    copy is refreshed; the app's own files are replaced.
    """

    stamp = os.path.join(dst, ".renpy-ios-version")
    try:
        with open(stamp) as f:
            if f.read().strip() == VERSION:
                return False
    except OSError:
        pass

    # A bundled game that replaces an older copy rather than adding to it
    # has .renpy-ios-clean in it: the old copy, with what Ren'Py made there,
    # goes first.
    if os.path.exists(os.path.join(src, ".renpy-ios-clean")) and os.path.isdir(dst):
        shutil.rmtree(dst, ignore_errors=True)
        log(f"removed the old copy {dst}")

    start = time.time()
    count = 0
    for dirpath, dirnames, filenames in os.walk(src):
        rel = os.path.relpath(dirpath, src)
        target = os.path.join(dst, rel) if rel != "." else dst
        os.makedirs(target, exist_ok=True)
        for fn in filenames:
            shutil.copyfile(os.path.join(dirpath, fn), os.path.join(target, fn))
            count += 1

    with open(stamp, "w") as f:
        f.write(VERSION)

    log(f"copied {count} files from {src} to {dst} in {time.time() - start:.1f} s")
    return True


def is_game(path):
    return os.path.isdir(os.path.join(path, "game"))


def choose_game(launcher):
    # Testing: RENPY_IOS_GAME (a directory under <data>/games, or a path)
    # starts that game instead of the launcher.
    chosen = os.environ.get("RENPY_IOS_GAME")
    if chosen:
        for path in (os.path.join(DATA, "games", chosen), chosen):
            if is_game(path):
                return path
        log(f"RENPY_IOS_GAME names {chosen!r}, which has no game directory")

    return launcher


def read_env():
    """<data>/env.txt: NAME=value lines, for testing."""

    try:
        with open(os.path.join(DATA, "env.txt"), encoding="utf-8") as f:
            lines = f.read().splitlines()
    except OSError:
        return

    for line in lines:
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            name, _, value = line.partition("=")
            os.environ[name.strip()] = value.strip()
            log(f"env {name.strip()}={value.strip()}")


def start_test_thread():
    """
    Testing from a computer, over SSH:

    - <data>/screenshot.txt (empty, or a number of seconds): Ren'Py's screen
      goes to <data>/screenshot.png that often (5 s);
    - a file <data>/do.tap=X,Y (fractions of the screen) is a tap there, and
      <data>/do.swipe=X0,Y0,X1,Y1 a finger drawn from one point to the
      other, done once while the file is there (removed and made again, it
      is done again).
    """

    import threading

    control = os.path.join(DATA, "screenshot.txt")
    try:
        with open(control) as f:
            interval = float(f.read().strip() or 5)
        shots = True
    except Exception:
        interval = 2
        shots = False

    def take():
        import renpy

        try:
            data = renpy.exports.screenshot_to_bytes((480, 320) if renpy.config.screen_width >= renpy.config.screen_height else (320, 480))
            tmp = os.path.join(DATA, "screenshot.tmp")
            with open(tmp, "wb") as f:
                f.write(data)
            os.replace(tmp, os.path.join(DATA, "screenshot.png"))
        except Exception as e:
            log("screenshot failed:", repr(e))

    done = set()

    def touch_actions():
        try:
            names = {n for n in os.listdir(DATA) if n.startswith("do.")}
        except OSError:
            return
        done.intersection_update(names)

        for name in sorted(names - done):
            done.add(name)
            kind, _, args = name[3:].partition("=")
            try:
                v = [float(a) for a in args.split(",")]
            except ValueError:
                v = [ ]

            if kind == "tap" and len(v) == 2:
                log("test: tap at", v)
                _renpy_ios.inject_touch(0, v[0], v[1])
                time.sleep(0.08)
                _renpy_ios.inject_touch(2, v[0], v[1])

            elif kind == "tap2" and len(v) == 2:
                # Two fingers, as UIKit gives them to SDL: the first is also
                # the mouse.
                log("test: two-finger tap at", v)
                _renpy_ios.inject_touch(0, v[0], v[1])
                _renpy_ios.inject_finger(0, 1, v[0], v[1])
                time.sleep(0.03)
                _renpy_ios.inject_finger(0, 2, v[0] + 0.1, v[1])
                time.sleep(0.1)
                _renpy_ios.inject_finger(2, 2, v[0] + 0.1, v[1])
                _renpy_ios.inject_finger(2, 1, v[0], v[1])
                _renpy_ios.inject_touch(2, v[0], v[1])

            elif kind == "swipe" and len(v) == 4:
                log("test: swipe from", v[:2], "to", v[2:])
                _renpy_ios.inject_touch(0, v[0], v[1])
                for i in range(1, 11):
                    time.sleep(0.02)
                    t = i / 10
                    _renpy_ios.inject_touch(1, v[0] + (v[2] - v[0]) * t, v[1] + (v[3] - v[1]) * t)
                _renpy_ios.inject_touch(2, v[2], v[3])

            else:
                log("test: not understood:", name)

    def sizes():
        """The window's size, its drawable size, and Ren'Py's, for the log."""

        import renpy
        import renpy.pygame as pygame

        draw = renpy.display.draw
        window = pygame.display.get_window()
        return (window.get_size() if window else None, getattr(draw, "physical_size", None),
                getattr(draw, "drawable_size", None))

    memlog = os.environ.get("RENPY_IOS_TEST_MEMLOG")

    def memory_log():
        """RENPY_IOS_TEST_MEMLOG=1: the memory every second, with what the
        main thread is in, from the start: where a game's memory goes."""

        import traceback

        main_id = threading.main_thread().ident
        ticks = 0
        while True:
            time.sleep(1)
            try:
                resident, free = _renpy_ios.memory()
                where = ""
                frame = sys._current_frames().get(main_id)
                if frame is not None:
                    stack = traceback.extract_stack(frame)
                    del frame
                    where = " <- ".join(f"{os.path.basename(f.filename)}:{f.lineno}" for f in reversed(stack[-4:]))
                log(f"memory {resident >> 20} MB resident, {free >> 20} MB free; {where}")
                ticks += 1
                if ticks % 5 == 1:
                    rows = sorted(_renpy_ios.vm_summary(), key=lambda r: -max(r[3], r[4]))[:8]
                    log("  by tag (resident/dirty/virtual MB): " + ", ".join(
                        f"{t}: {r >> 20}/{d >> 20}/{v >> 20}" for t, n, v, r, d in rows))
            except Exception as e:
                log("memory log:", repr(e))
                return

    if memlog:
        threading.Thread(target=memory_log, daemon=True, name="ios-memlog").start()

    # RENPY_IOS_TEST_HWVIDEO=<copies dir>|<movie name>: reads 600 frames of
    # the movie's H.264 copy, as a movie would, with the memory before and
    # after.
    hwvideo = os.environ.get("RENPY_IOS_TEST_HWVIDEO")

    def hw_video_bench():
        cache, _, name = hwvideo.partition("|")
        time.sleep(15)
        log("hw video bench: memory before", _renpy_ios.memory())
        _renpy_ios.set_video_cache(cache)
        frames, seconds = _renpy_ios.video_bench(name, 600)
        log(f"hw video bench: {frames} frames in {seconds:.1f} s, {frames / max(seconds, 0.001):.1f} a second")
        log("hw video bench: memory after", _renpy_ios.memory())

    if hwvideo:
        threading.Thread(target=hw_video_bench, daemon=True, name="ios-hwbench").start()

    # RENPY_IOS_TEST_SAVE=<slot>,<seconds>: that many seconds into the game,
    # loads the slot; as many again later, saves to slot "ios-test" and
    # deletes it, with how long each took.
    save_test = os.environ.get("RENPY_IOS_TEST_SAVE")

    def save_bench():
        import renpy

        slot, _, delay = save_test.partition(",")
        delay = float(delay or 60)

        def load():
            log("save bench: loading", slot)
            renpy.exports.load(slot)

        def save():
            started = time.time()
            renpy.exports.save("ios-test", "save bench")
            saved = time.time()
            renpy.exports.unlink_save("ios-test")
            log(f"save bench: saved in {saved - started:.1f} s, deleted in {time.time() - saved:.1f} s")

        time.sleep(delay)
        renpy.exports.invoke_in_main_thread(load)
        time.sleep(delay)
        renpy.exports.invoke_in_main_thread(save)

    if save_test:
        threading.Thread(target=save_bench, daemon=True, name="ios-savebench").start()

    def loop():
        import renpy

        complained = False
        last_shot = 0
        last_sizes = None
        while True:
            time.sleep(0.5)
            try:
                if renpy.display.draw is None or _renpy_ios.in_background():
                    continue

                touch_actions()

                now = sizes()
                if now != last_sizes:
                    log("window, physical, drawable:", now)
                    # Only when testing: it asks the system's own windows
                    # and controllers too.
                    if shots:
                        log("UIKit:", _renpy_ios.describe_ui())
                    last_sizes = now

                if (shots or os.path.exists(control)) and time.time() - last_shot >= interval:
                    last_shot = time.time()
                    renpy.exports.invoke_in_main_thread(take)
            except Exception as e:
                if not complained:
                    log("test thread:", repr(e))
                    complained = True

    threading.Thread(target=loop, daemon=True, name="ios-test").start()


def start_watchdog():
    """
    A hang that leaves the app answering -- Ren'Py waiting for something
    that never comes -- shows in no log. So every 5 s Ren'Py's main thread is
    looked at, and when its Python stack has stood still for 10 s, the stack
    goes to renpy-ios.log, with the statement being run and the memory:
    once per standstill, 40 a run at most. (Reading a line of dialogue is a
    standstill too.)
    """

    import threading
    import traceback

    main_id = threading.main_thread().ident

    def describe():
        import renpy

        rv = [ ]

        try:
            node = renpy.game.script.namemap.get(renpy.game.context().current)
            if node is not None:
                rv.append(f"statement {node.filename}:{node.linenumber}")
        except Exception:
            pass

        try:
            resident, free = _renpy_ios.memory()
            rv.append(f"memory {resident >> 20} MB resident, {free >> 20} MB free")
        except Exception:
            pass

        return rv

    def loop():
        last = None
        still = 0
        logged = 0

        while logged < 40:
            time.sleep(5)

            frame = sys._current_frames().get(main_id)
            if frame is None:
                continue

            stack = traceback.extract_stack(frame)[-14:]
            del frame

            sig = tuple((f.filename, f.lineno) for f in stack)
            if sig == last:
                still += 1
            else:
                last = sig
                still = 0

            if still == 2:
                logged += 1
                log("main thread still for 10 s, at:")
                for f in stack:
                    log(f"    {f.filename}:{f.lineno} {f.name}")
                for line in describe():
                    log("    " + line)

    threading.Thread(target=loop, daemon=True, name="ios-watchdog").start()


def main():
    log("starting, app version", VERSION, "on iOS", _renpy_ios.system_version, _renpy_ios.machine)

    sys.stdout = sys.stderr = LiveLog(os.path.join(DATA, "log.txt"))

    read_env()

    try:
        import site  # noqa: F401
    except Exception:
        import traceback

        log("site failed to import:", traceback.format_exc())

    common = os.path.join(DATA, "renpy-common")
    sync(os.path.join(BUNDLE, "renpy", "common"), common)
    os.environ["RENPY_IOS_COMMON"] = common

    # The games that come with the app, but those the player removed in the
    # launcher (<data>/games/.removed, a name a line).
    bundled = os.path.join(BUNDLE, "games")
    try:
        with open(os.path.join(DATA, "games", ".removed"), encoding="utf-8") as f:
            removed = {l.strip() for l in f if l.strip()}
    except OSError:
        removed = set()

    if os.path.isdir(bundled):
        for name in os.listdir(bundled):
            if name not in removed:
                sync(os.path.join(bundled, name), os.path.join(DATA, "games", name))

    launcher = os.path.join(DATA, "launcher")
    sync(os.path.join(BUNDLE, "launcher"), launcher)
    os.environ["RENPY_IOS_LAUNCHER"] = launcher

    # What Ren'Py rebuilds by itself needs no backup.
    for name in ("renpy-common", "launcher"):
        _renpy_ios.exclude_from_backup(os.path.join(DATA, name))

    start_test_thread()
    start_watchdog()

    basedir = choose_game(launcher)
    log("game", basedir)

    # renpy.py <basedir>, as __main__, from the bundle: Ren'Py's base
    # directory is where renpy.py is.
    script = os.path.join(BUNDLE, "renpy.pyc")
    sys.argv = [os.path.join(BUNDLE, "renpy.py"), basedir]

    import runpy
    import traceback

    try:
        runpy.run_path(script, run_name="__main__")
    except SystemExit as e:
        log("Ren'Py exited with", repr(e.code))
        if e.code not in (None, 0):
            log("".join(traceback.format_exception(e)))
        raise
    except BaseException:
        log("Ren'Py failed:\n" + traceback.format_exc())
        raise
    return 0


def run():
    """
    What the shell calls: main(), with the status Ren'Py exits with as the
    return value rather than as SystemExit.
    """

    try:
        return main() or 0
    except SystemExit as e:
        if e.code is None:
            return 0
        if isinstance(e.code, int):
            return e.code
        return 1
