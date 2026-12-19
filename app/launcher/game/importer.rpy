## Importing a game, four ways, so that every iOS from 5 on has one:
##
##   From a computer, over Wi-Fi   the launcher serves a page on the local
##                                 network (http://<the device's address>:8080)
##                                 where a .zip of a game is dropped; it is
##                                 unpacked as it arrives. Any iOS.
##   From this device's files      the launcher's own file browser, as on
##                                 Windows 10 Mobile: a game's folder (the one
##                                 with game in it) is copied in, a .zip
##                                 unpacked. Any iOS. Out of the sandbox (the
##                                 debs, TrollStore) it sees the whole device;
##                                 in it, the app's own Documents, where
##                                 iTunes' file sharing puts files.
##   From another app              iOS 11 and later: the system's picker
##                                 (Files, iCloud Drive...), a .zip or (iOS 13)
##                                 a folder. _renpy_ios.pick_game.
##   Open in Ren'Py                a .zip opened in Ren'Py from Safari, Mail or
##                                 any app lands in Documents/Inbox, which the
##                                 launcher lists for unpacking. Any iOS.
##
## Every import ends in Documents/RenPy/games/<name>.

init -9 python:
    import os
    import threading
    import time

    IOS_INCOMING = os.path.join(IOS_DATA, "incoming")

    # Copying a folder in, on a thread, with its progress in the same
    # ios_unpack_state as unpacking a .zip, which the launcher shows.

    def ios_copy_worker(src, move=False):
        import shutil

        state = ios_unpack_state
        name = os.path.basename(os.path.normpath(src))
        dest = os.path.join(ios_roots()[0], name)
        # Copied into a hidden folder, and given the game's name only when
        # whole: a copy cut short is never taken for the game.
        part = ios_part_path(dest)
        state.update(state="copying", name=name, done=0, total=0, error="")
        ios_keep_awake(True)

        try:
            if os.path.exists(dest):
                raise Exception("there is a game of that name already")

            if move:
                os.rename(src, dest)
            else:
                if os.path.exists(part):
                    shutil.rmtree(part)

                files = [ ]
                for dirpath, dirnames, filenames in os.walk(src):
                    for fn in filenames:
                        f = os.path.join(dirpath, fn)
                        if not ios_engine_file(os.path.relpath(f, src)):
                            files.append(f)
                state["total"] = len(files)

                for f in files:
                    target = os.path.join(part, os.path.relpath(f, src))
                    os.makedirs(os.path.dirname(target), exist_ok=True)
                    shutil.copyfile(f, target)
                    state["done"] += 1

                os.rename(part, dest)

            ios_log("copied " + src + " into " + dest)
            state["state"] = "done"

        except Exception as e:
            ios_log("copying " + src + " failed: " + repr(e))
            state.update(state="failed", error=str(e))
            shutil.rmtree(part, ignore_errors=True)

        finally:
            ios_keep_awake(False)

    def ios_copy(src, move=False):
        if ios_unpack_state["state"] in ("unpacking", "copying"):
            return
        store.ios_notice = ""
        threading.Thread(target=ios_copy_worker, args=(src, move), daemon=True).start()
        renpy.restart_interaction()

    ############################################################################
    # Over Wi-Fi: a page served on the local network.

    IOS_UPLOAD_PAGE = """<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Ren'Py on {device}</title>
<meta name="viewport" content="width=device-width">
<style>
body {{ font-family: sans-serif; background: #1b2337; color: #fff; max-width: 40em; margin: 2em auto; padding: 0 1em; }}
#drop {{ border: 3px dashed #9aa6c6; border-radius: 12px; padding: 3em 1em; text-align: center; color: #9aa6c6; }}
#drop.over {{ border-color: #ffd27f; color: #ffd27f; }}
li {{ margin: .3em 0; }}
.small {{ color: #9aa6c6; }}
</style></head><body>
<h1>Ren'Py on {device}</h1>
<p>Drop a <b>.zip</b> of a game here -- a Ren'Py game's folder, the one with <b>game</b> in it, zipped.
It is unpacked on the device as it arrives, and shows in the launcher.</p>
<div id="drop">Drop .zip files here, or <input type="file" id="file" accept=".zip" multiple></div>
<ul id="log"></ul>
<p class="small">Games on the device: {games}</p>
<script>
var log = document.getElementById("log");
function send(files, i) {{
  if (i >= files.length) return;
  var f = files[i];
  var li = document.createElement("li");
  li.textContent = f.name + ": sending...";
  log.appendChild(li);
  var x = new XMLHttpRequest();
  x.open("PUT", "/upload?name=" + encodeURIComponent(f.name));
  x.upload.onprogress = function(e) {{
    if (e.lengthComputable) li.textContent = f.name + ": " + Math.round(100 * e.loaded / e.total) + "%";
  }};
  x.onload = function() {{ li.textContent = f.name + ": " + x.responseText; send(files, i + 1); }};
  x.onerror = function() {{ li.textContent = f.name + ": the connection failed"; send(files, i + 1); }};
  x.send(f);
}}
var drop = document.getElementById("drop");
drop.ondragover = function(e) {{ e.preventDefault(); drop.className = "over"; }};
drop.ondragleave = function() {{ drop.className = ""; }};
drop.ondrop = function(e) {{ e.preventDefault(); drop.className = ""; send(e.dataTransfer.files, 0); }};
document.getElementById("file").onchange = function() {{ send(this.files, 0); }};
</script></body></html>
"""

    ios_wifi = { "server" : None, "address" : "", "error" : "", "received" : "" }

    def ios_local_address():
        """The device's address on the local network, if it has one."""

        import socket

        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            # No packet is sent: this only picks the route, and its address.
            s.connect(("10.255.255.255", 1))
            return s.getsockname()[0]
        except Exception:
            return None
        finally:
            s.close()

    def ios_wifi_start():
        import http.server
        import socketserver

        if ios_wifi["server"] is not None:
            return

        address = ios_local_address()
        if not address or address.startswith("127."):
            ios_wifi.update(error="This device is on no Wi-Fi network.", address="")
            renpy.restart_interaction()
            return

        class Handler(http.server.BaseHTTPRequestHandler):

            def log_message(self, fmt, *args):
                pass

            def reply(self, code, text, kind="text/plain; charset=utf-8"):
                data = text.encode("utf-8")
                self.send_response(code)
                self.send_header("Content-Type", kind)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def do_GET(self):
                import html

                games = ", ".join(html.escape(n) for n, _ in ios_find_games()) or "none yet"
                device = html.escape(ios_device_name())
                self.reply(200, IOS_UPLOAD_PAGE.format(device=device, games=games), "text/html; charset=utf-8")

            def do_PUT(self):
                from urllib.parse import urlparse, parse_qs

                query = parse_qs(urlparse(self.path).query)
                name = os.path.basename((query.get("name") or [ "game.zip" ])[0])
                if not name.lower().endswith(".zip"):
                    self.reply(400, "only .zip files are taken")
                    return

                length = int(self.headers.get("Content-Length", "0"))
                os.makedirs(IOS_INCOMING, exist_ok=True)
                path = os.path.join(IOS_INCOMING, name)
                part = path + ".part"

                ios_log("receiving {} ({} bytes) over Wi-Fi".format(name, length))
                ios_wifi["received"] = "Receiving " + name + "..."

                try:
                    with open(part, "wb") as f:
                        left = length
                        while left > 0:
                            chunk = self.rfile.read(min(left, 1 << 20))
                            if not chunk:
                                raise Exception("the connection closed early")
                            f.write(chunk)
                            left -= len(chunk)
                    os.replace(part, path)
                except Exception as e:
                    try:
                        os.unlink(part)
                    except Exception:
                        pass
                    ios_wifi["received"] = ""
                    self.reply(500, "not received: " + str(e))
                    return

                # One unpacking at a time.
                while ios_unpack_state["state"] in ("unpacking", "copying"):
                    time.sleep(0.2)

                ios_unpack_worker(path)
                ios_wifi["received"] = ""

                if ios_unpack_state["state"] == "done":
                    self.reply(200, "unpacked, and in the launcher")
                else:
                    self.reply(500, "could not be unpacked: " + ios_unpack_state["error"])

        class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
            daemon_threads = True
            allow_reuse_address = True

        for port in range(8080, 8090):
            try:
                server = Server(("", port), Handler)
                break
            except OSError:
                server = None

        if server is None:
            ios_wifi.update(error="No port to serve the page on.", address="")
            renpy.restart_interaction()
            return

        threading.Thread(target=server.serve_forever, daemon=True, name="ios-wifi-import").start()
        ios_wifi.update(server=server, address="http://{}:{}/".format(address, server.server_address[1]), error="")
        ios_log("serving the import page at " + ios_wifi["address"])
        renpy.restart_interaction()

    def ios_wifi_stop():
        server = ios_wifi["server"]
        if server is None:
            return
        ios_wifi["server"] = None
        threading.Thread(target=server.shutdown, daemon=True).start()
        ios_log("stopped the import page")

    def ios_device_name():
        try:
            import _renpy_ios
            return _renpy_ios.machine
        except Exception:
            return "iOS"

    ############################################################################
    # This device's files: the launcher's own file browser.

    def ios_readable(path):
        try:
            os.listdir(path)
            return True
        except Exception:
            return False

    def ios_browse_places():
        """[(label, path)]: where the browser can start, those it may read."""

        documents = os.path.dirname(IOS_DATA)
        places = [
            ("Ren'Py's Documents", documents),
            ("Documents", "/var/mobile/Documents"),
            ("Media", "/var/mobile/Media"),
            ("Home", "/var/mobile"),
            ("Device", "/"),
        ]
        rv = [ ]
        for label, path in places:
            if ios_readable(path) and path not in [ p for _, p in rv ]:
                rv.append((label, path))
        return rv

    def ios_browse_start():
        """The folder the browser opens in: the whole device's home if the
        sandbox lets the app read it, the app's own Documents otherwise."""

        if ios_readable("/var/mobile/Documents"):
            return "/var/mobile/Documents"
        return os.path.dirname(IOS_DATA)

    def ios_browse_entries(path):
        """[(name, path, kind)] of what is in path: kind is "game" (a folder
        with game in it), "folder" or "zip"."""

        rv = [ ]
        try:
            names = sorted(os.listdir(path), key=lambda n: n.lower())
        except Exception:
            return rv
        for n in names:
            if n.startswith("."):
                continue
            p = os.path.join(path, n)
            if os.path.isdir(p):
                rv.append((n, p, "game" if os.path.isdir(os.path.join(p, "game")) else "folder"))
            elif n.lower().endswith(".zip"):
                rv.append((n, p, "zip"))
        return rv

    def ios_browse_open():
        store.ios_browse_path = ios_browse_start()
        renpy.show_screen("ios_browse")
        renpy.restart_interaction()

    def ios_unpack_copy(zpath):
        """A .zip from the browser: unpacked from a copy, so that the
        player's own file stays where it is."""

        import shutil

        def work():
            os.makedirs(IOS_INCOMING, exist_ok=True)
            copy = os.path.join(IOS_INCOMING, os.path.basename(zpath))
            ios_unpack_state.update(state="copying", name=os.path.basename(zpath), done=0, total=1, error="")
            try:
                shutil.copyfile(zpath, copy)
            except Exception as e:
                ios_unpack_state.update(state="failed", error=str(e))
                return
            ios_unpack_worker(copy)

        if ios_unpack_state["state"] in ("unpacking", "copying"):
            return
        store.ios_notice = ""
        threading.Thread(target=work, daemon=True).start()
        renpy.restart_interaction()

    ############################################################################
    # Another app, through the system's picker (iOS 11 and later): the shell
    # copies what is picked into Documents/RenPy/incoming; a .zip is
    # unpacked from there, a game's folder moved into games.

    def ios_can_pick():
        try:
            import _renpy_ios
            return _renpy_ios.can_pick_game()
        except Exception:
            return False

    def ios_pick():
        import _renpy_ios
        store.ios_notice = ""
        os.makedirs(IOS_INCOMING, exist_ok=True)
        _renpy_ios.pick_game(IOS_INCOMING)
        renpy.restart_interaction()

    def ios_poll_pick():
        import _renpy_ios

        state, path, error = _renpy_ios.pick_status()
        if state not in ("picking", "copying"):
            store.ios_picking = False
        if state == "done":
            _renpy_ios.pick_reset()
            if path.lower().endswith(".zip"):
                ios_unpack(path)
            elif os.path.isdir(os.path.join(path, "game")):
                ios_copy(path, move=True)
            else:
                import shutil
                shutil.rmtree(path, ignore_errors=True)
                store.ios_notice = "That folder has no game folder in it."
        elif state == "failed":
            _renpy_ios.pick_reset()
            store.ios_notice = "Import failed: " + error
        renpy.restart_interaction()

    def ios_pick_busy():
        try:
            import _renpy_ios
            return _renpy_ios.pick_status()[0] in ("picking", "copying")
        except Exception:
            return False

default ios_browse_path = "/var/mobile"

style ios_row is ios_button:
    padding (24, 10)

screen ios_import():
    modal True
    zorder 100

    add Solid("#1b2337")

    if ios_pick_busy() or ios_unpack_state["state"] in ("unpacking", "copying") or ios_wifi["received"]:
        timer 0.5 repeat True action Function(ios_poll_unpack)
    if ios_pick_busy() or (ios_can_pick() and store.ios_picking):
        timer 0.5 repeat True action Function(ios_poll_pick)

    vbox:
        xfill True
        spacing 18

        frame:
            xfill True
            background Solid("#2c3a5e")
            padding (30, 12)
            text "Import a game" style "ios_text" size 36 bold True

        vbox:
            xpos 30
            xmaximum config.screen_width - 60
            spacing 14

            text "A game is the folder a PC release unpacks to, the one with game in it, or a .zip of it.":
                style "ios_small"

            # Over Wi-Fi.
            if ios_wifi["server"] is None:
                textbutton "From a computer, over Wi-Fi":
                    style "ios_tool"
                    text_style "ios_text"
                    action Function(ios_wifi_start)
                if ios_wifi["error"]:
                    text ios_wifi["error"] style "ios_small" color "#ffd27f"
            else:
                text "On a computer on the same network, open:" style "ios_small"
                text ios_wifi["address"] style "ios_text" color "#ffd27f" size 40
                text "and drop a .zip of the game onto the page. Keep this screen open until it is unpacked.":
                    style "ios_small"
                if ios_wifi["received"]:
                    text ios_wifi["received"] style "ios_small" color "#ffd27f"

            textbutton "From this device's files":
                style "ios_tool"
                text_style "ios_text"
                action Function(ios_browse_open)

            if ios_can_pick():
                textbutton "From another app (Files, iCloud Drive...)":
                    style "ios_tool"
                    text_style "ios_text"
                    action [ SetVariable("ios_picking", True), Function(ios_pick) ]

            text "Or open a .zip of a game in Ren'Py from Safari, Mail or another app (\"Open in...\"), or copy it into Ren'Py's Documents with iTunes' file sharing: it shows in the list.":
                style "ios_small"

            if ios_notice:
                text ios_notice style "ios_small" color "#ffd27f" substitute False

            if ios_unpack_text():
                text ios_unpack_text() style "ios_small" color "#ffd27f" substitute False

    textbutton "Done":
        style "ios_tool"
        text_style "ios_text"
        xalign 0.5
        yalign 0.97
        action [ Function(ios_wifi_stop), Function(ios_refresh), Hide("ios_import") ]

screen ios_browse():
    modal True
    zorder 150

    add Solid("#1b2337")

    vbox:
        xfill True
        yfill True

        frame:
            xfill True
            background Solid("#2c3a5e")
            padding (24, 10)

            vbox:
                spacing 8

                hbox:
                    spacing 12
                    for label, place in ios_browse_places():
                        textbutton label:
                            style "ios_tool"
                            padding (16, 8)
                            text_style "ios_small"
                            text_color ("#ffd27f" if place == ios_browse_path else "#ffffff")
                            action SetVariable("ios_browse_path", place)

                hbox:
                    spacing 16
                    textbutton "Up":
                        style "ios_tool"
                        padding (16, 8)
                        text_style "ios_small"
                        sensitive (ios_browse_path != "/")
                        action SetVariable("ios_browse_path", os.path.dirname(ios_browse_path) or "/")
                    text ios_browse_path style "ios_small" yalign 0.5 substitute False

        viewport:
            draggable True
            mousewheel True
            ysize config.screen_height - 210

            vbox:
                xfill True
                spacing 4

                # The folder itself may be a game's.
                if os.path.isdir(os.path.join(ios_browse_path, "game")):
                    textbutton ("Import this folder's game"):
                        style "ios_row"
                        text_style "ios_text"
                        text_color "#ffd27f"
                        action [ Function(ios_copy, ios_browse_path), Hide("ios_browse") ]

                $ ios_entries = ios_browse_entries(ios_browse_path)

                for name, path, kind in ios_entries:
                    if kind == "game":
                        textbutton (name + "  --  import this game"):
                            style "ios_row"
                            text_style "ios_text"
                            text_color "#ffd27f"
                            substitute False
                            action [ Function(ios_copy, path), Hide("ios_browse") ]
                    elif kind == "zip":
                        textbutton (name + "  --  unpack"):
                            style "ios_row"
                            text_style "ios_text"
                            text_color "#c9d4f0"
                            substitute False
                            action [ Function(ios_unpack_copy, path), Hide("ios_browse") ]
                    else:
                        textbutton (name + "/"):
                            style "ios_row"
                            text_style "ios_text"
                            substitute False
                            action SetVariable("ios_browse_path", path)

                if not ios_entries:
                    text ("Nothing here, or nothing this app may read." if not ios_readable(ios_browse_path) else "No folders or .zip files here."):
                        style "ios_small"
                        xpos 30
                        ypos 20

        textbutton "Cancel":
            style "ios_tool"
            text_style "ios_text"
            xalign 0.5
            action Hide("ios_browse")

default ios_picking = False
