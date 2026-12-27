## Movies by the device's H.264 hardware.
##
## An iPad 2 can't decode a game's VP9 (or VP8, Theora) movies at 30 frames
## a second with its CPU, but its video hardware decodes H.264 for free. So
## every game's movies are made over, here on the device, into H.264 copies
## (in Documents/RenPy/videos/<game>), by its hardware encoder; Ren'Py plays
## a movie from its copy when there is one (renpy-ios's shell, video.m), and
## its sound from the movie itself. It runs in the background of the
## launcher, a game at a time, and stops while a game is played; a movie
## already made over is not made again unless it changed.

init -8 python:
    import threading
    import time

    IOS_VIDEOS = os.path.join(IOS_DATA, "videos")

    # What ffmpeg decodes on the CPU here. (H.264 in .mp4 and .mov has no
    # decoder in this build, so it isn't one of them.)
    IOS_MOVIE_EXTS = (".webm", ".mkv", ".ogv", ".avi", ".mpg", ".mpeg")

    ios_video = dict(running=False, stop=False, path="", done=0, total=0, name="", failed=0)
    ios_video_pending = { }
    ios_video_thread = [ None ]

    def ios_video_cache(game_path):
        return os.path.join(IOS_VIDEOS, os.path.basename(os.path.normpath(game_path)))

    def ios_movies_to_make(game_path):
        """[(name, source, copy)] of a game's movies without a fresh copy."""

        import _renpy_ios

        gamedir = os.path.join(game_path, "game")
        cache = ios_video_cache(game_path)
        rv = [ ]

        for dirpath, dirnames, filenames in os.walk(gamedir):
            dirnames[:] = [ d for d in dirnames if d not in ("cache", "saves") and not d.startswith(".") ]

            for fn in filenames:
                if os.path.splitext(fn)[1].lower() not in IOS_MOVIE_EXTS:
                    continue

                src = os.path.join(dirpath, fn)
                name = os.path.relpath(src, gamedir).replace("\\", "/")
                dst = _renpy_ios.video_copy_path(cache, name)

                # A copy without a frame (1 KB) is made again.
                try:
                    if os.path.getmtime(dst) >= os.path.getmtime(src) and os.path.getsize(dst) >= 1024:
                        continue
                except OSError:
                    pass

                # One that can't be made over isn't tried at every start. But
                # "no pixel buffer" is the system's refusal, not the movie's
                # fault (iOS 14, before the app asked for IOSurface).
                try:
                    with open(dst + ".failed") as f:
                        if f.read() != "no pixel buffer":
                            continue
                except OSError:
                    pass

                rv.append((name, src, dst))

        rv.sort()
        return rv

    def ios_video_worker(games):
        import _renpy_ios

        state = ios_video
        ios_keep_awake(True)

        try:
            work = [ ]
            for path in games:
                todo = ios_movies_to_make(path)
                ios_video_pending[path] = len(todo)
                if todo:
                    work.append((path, todo))

            for path, todo in work:
                os.makedirs(ios_video_cache(path), exist_ok=True)
                state.update(path=path, done=0, total=len(todo), name="", failed=0)
                ios_log("video: making over {} movies of {}".format(len(todo), path))

                for name, src, dst in todo:
                    if state["stop"]:
                        return

                    state["name"] = name
                    started = time.time()
                    ok, error = _renpy_ios.transcode_video(src, dst)

                    if ok:
                        ios_log("video: {} made over in {:.0f} s".format(name, time.time() - started))
                    elif state["stop"] or _renpy_ios.in_background():
                        # Stopped, or the encoder was taken away with the
                        # screen: again next time.
                        return
                    else:
                        ios_log("video: {} can't be made over: {}".format(name, error))
                        state["failed"] += 1
                        try:
                            with open(dst + ".failed", "w") as f:
                                f.write(error)
                        except Exception:
                            pass

                    state["done"] += 1
                    ios_video_pending[path] = state["total"] - state["done"]

        except Exception as e:
            ios_log("video: " + repr(e))

        finally:
            state.update(running=False, path="", name="")
            ios_keep_awake(False)

    def ios_video_start():
        if ios_video["running"]:
            return
        games = [ path for _name, path in ios_find_games() ]
        ios_video.update(running=True, stop=False)
        t = threading.Thread(target=ios_video_worker, args=(games,), daemon=True)
        ios_video_thread[0] = t
        t.start()

    def ios_video_stop():
        """Before a game starts: it has the CPU and the encoder to itself."""

        import _renpy_ios

        if not ios_video["running"]:
            return
        ios_video["stop"] = True
        _renpy_ios.transcode_cancel()
        t = ios_video_thread[0]
        if t is not None:
            t.join(10)

    def ios_video_text(path):
        """What the game's row says of its movies, or ""."""

        s = ios_video
        if s["running"] and s["path"] == path and s["total"]:
            import _renpy_ios

            done, total = _renpy_ios.transcode_progress()
            percent = (100 * done // total) if total else 0
            return "Preparing its movies for this device: {} of {} -- {} {}%".format(
                s["done"] + 1, s["total"], os.path.basename(s["name"]), min(percent, 99))

        pending = ios_video_pending.get(path, 0)
        if pending:
            return "{} movies to prepare for this device".format(pending)

        return ""

default ios_video_started = ios_video_start()
