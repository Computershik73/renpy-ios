# renpy-ios

**Ren'Py** for **iOS 5 and later**: the visual novel engine (8.7.0 from Ren'Py's master, on
SDL3 and Python 3.12) in one app for every iPhone, iPod touch and iPad from iOS 5 on -- armv7
from the iPhone 3GS and the iPad 1 (iOS 5.0 to 10.3.3), arm64 from the iPhone 5s (iOS 7.0 to
today's), in one fat executable.

Port by **Computershik** -- news and builds in the Telegram channel [t.me/cmplog](https://t.me/cmplog).
After the port to Windows 10 Mobile, [renpy-w10m](https://github.com/Computershik73/renpy-w10m),
whose way it follows.

**Download:** the debs and the ipa of every release are on the
[releases page](https://github.com/Computershik73/renpy-ios/releases).

One app holds the engine, a launcher that lists the games on the device, and two bundled games:
The Question and the Ren'Py Tutorial. Tapping a game restarts Ren'Py in the same process with
that game. Leaving the game brings you back to the launcher.

Status (2026-12-20): runs on an iPad 2 with iOS 6.1.3 (armv7): the launcher, The Question and
the Tutorial, touch, a swipe back to the launcher, and switching games, on OpenGL ES 2 at the
full 1024x768 screen. Release 8.7.0.45 also runs on an iPhone 4 with iOS 7.1.2 (PowerVR SGX
535, the Retina screen's 960x640): the launcher, The Question, the gestures, leaving the app and
coming back. The arm64 slice builds and passes its checks, but has not run yet. The app
is landscape only: visual novels are wide, and a portrait game is letterboxed.

The [Umineko fan port](https://t.me/innocence_translations/789) works too: its opening plays at
30 frames a second and it saves in a couple of seconds. Its movies are VP9, though, which the
launcher makes over into H.264 for the device's hardware before they play well (see
[Big games on small devices](#big-games-on-small-devices)): that takes a while, once -- about
40 minutes on an iPad 2 for Umineko's 232 movies. A game started before then plays its movies
decoded by the CPU, which stutters.

## Packages

From the [releases page](https://github.com/Computershik73/renpy-ios/releases):

| File | For |
|---|---|
| `ru.computershik.renpy_<v>_iphoneos-arm.deb` | jailbroken iOS 5 to 14 (rootful, `/Applications/RenPy.app`), armv7 and arm64 |
| `ru.computershik.renpy_<v>_iphoneos-arm64.deb` | rootless jailbreaks, iOS 15 and later (`/var/jb/Applications/RenPy.app`), arm64 |
| `RenPy.ipa` | armv7 and arm64: TrollStore, AppSync, or a signing service |

Each executable is pseudo-signed by ldid with the signatures every iOS asks for at once: a SHA-1
CodeDirectory in slot 0, the only one iOS 5 to 10 read; a SHA-256 CodeDirectory beside it, which
iOS 11 and later prefer and iOS 15 and later require; and the entitlements both in XML and in
DER, which iOS 15 and later read. [`tools/check-signature.py`](tools/check-signature.py) checks
every slice of every package for all of it, and that both CodeDirectories hash both entitlement
blobs. The debs' entitlements run the app outside the sandbox (it reads
`/var/mobile/Media/RenPy`); the ipa's are an ordinary app's.

## Controls

| Gesture | Effect |
|---|---|
| Tap | a click |
| Swipe up | the game menu, as escape on a PC |
| Swipe down | in a menu: closes it. At the game's main menu: back to the launcher |
| Two-finger tap | the back button, anywhere: opens the game menu, closes a menu, leaves the main menu for the launcher -- also in a game that takes swipes for itself (Umineko) |
| A tap just beside a small button | the button: buttons drawn for a mouse pointer reach further for a finger |
| Dragging a list | scrolls it, also where a game made for a PC only scrolls with the mouse wheel |

Games made from Ren'Py's own template also switch to its touch layout (bigger buttons, a quick
menu at the bottom), as the port reports itself as a phone or a tablet.

## Games

A game is the folder a PC release unpacks to, the one with `game` in it, or a `.zip` of it.
The launcher's **Import a game...** brings one in, on any iOS:

- **From a computer over Wi-Fi**: the launcher serves a page at the address it shows
  (`http://<device>:8080/`); a browser on the same network uploads `.zip` files there, and they
  are unpacked as they arrive. From a shell:
  `curl -T game.zip "http://<device>:8080/upload?name=game.zip"`.
- **From this device's files**: the launcher's own file browser, as on Windows 10 Mobile. A
  game's folder is copied in, a `.zip` unpacked (from a copy: the player's file stays).
  Installed from the deb, or out of the sandbox with TrollStore, it sees the whole device;
  installed in the sandbox, the app's own Documents.
- **From another app** (iOS 11 and later): the system's document picker, Files and the cloud
  drives; a game's folder from iOS 13.
- **Open in Ren'Py**: a `.zip` opened in Ren'Py from Safari, Mail or any app lands in
  `Documents/Inbox` and is offered for unpacking.

The launcher also finds games put there by hand:

- `Documents/RenPy/games` of the app: through iTunes' file sharing (the app shares its
  Documents), or a file manager. An app installed from the deb has `/var/mobile` as its home,
  so that is `/var/mobile/Documents/RenPy/games`.
- `/var/mobile/Media/RenPy` on a jailbroken device, where any computer can copy files (AFC).

A `.zip` of a game in `Documents`, `Documents/Inbox`, `Documents/RenPy` or `Media/RenPy` is
offered for unpacking: iTunes copies files more willingly than folders. Saves go to
`Documents/RenPy/saves/<game>`. **Saves** in a
game's row clears them: where the game was left, which it goes back to by itself (for a
game that comes back to an error), the autosaves, the player's saves, and the settings
and progress.

## How Ren'Py runs on iOS 5

| Need | Solution |
|---|---|
| **The build** | Theos: every library is a Theos static library (`theos/*.mk`, an explicit source list with the flags of each group), linked into the app by path, with Theos's clang 11. What picks its own sources -- FFmpeg's, dav1d's, OpenSSL's, libffi's and xz's build systems, CPython's configure for `pyconfig.h` -- runs first ([`tools/prepare.mk`](tools/prepare.mk)), with Cython, the staged bundle and the icons. Theos links, signs with ldid and makes the rootful deb; [`tools/package.sh`](tools/package.sh) the rootless deb and the ipa. |
| **Two cpus** | Two slices (Theos's architectures) and a fat executable. Each slice has three SDKs: the oldest with its cpu for every C library (armv7: 5.1, arm64: 7.1), so that a function its first iOS lacks fails to compile; a newer one for the Objective-C, with `-Werror=unguarded-availability` (armv7: 9.3; arm64: 16.5, so that SDL's code for today's devices -- scenes, safe areas, fast screens, the pointer -- is in); and the link (armv7: 6.1, whose armv7 libraries are real; arm64: 16.5). CPython and FFmpeg are configured for each slice. |
| **The first iOS of each cpu, checked** | `tools/check-imports.py` looks up every strong import of each slice in its oldest SDK's own libraries, by their export tries and with what they re-export, and every library the slice loads: armv7's 740 in iOS 5.1, arm64's 733 in iOS 7.1. AVFoundation's AVFAudio is iOS 9's, so the arm64 slice keeps it behind its umbrella (`-no_implicit_dylibs`). armv7 starts at `crt1.3.1.o`, as an iOS 5 executable must. |
| **SDL3 on iOS 5** | SDL 3.4.8 wants iOS 11. [`patches/sdl3`](patches/sdl3): what iOS 10-13 brought (scenes, the pointer, presses, safe areas, EDR, frame rate ranges) is left out of a build with an old SDK, and behind runtime checks in the arm64 build; what iOS 6-9 brought is used behind a runtime check with the older way otherwise (`CADisplayLink.frameInterval`, the screen's `scale`, Info.plist's orientations, `shouldAutorotateToInterfaceOrientation:`, the APPLE multisample extension, UIAlertView before UIAlertController); CoreAudio's session works the iOS 5 way (`setCategory:`, the C session's mix-with-others, the session delegate's interruptions). The iOS 7 MFi joystick driver is left out. |
| **Python 3.12** | CPython 3.12.8, configured for each slice against its oldest SDK and compiled by Theos, as one static library with its modules built in -- `ssl` and `hashlib` (OpenSSL 3.3.2), `ctypes` (libffi 3.4.8), `sqlite3` (SQLite 3.46.1), `lzma` (xz 5.4.2), `decimal` in C, with certifi's certificates. [`patches/python`](patches/python): cross builds for Darwin (after renpy-build's), the thread state in a pthread key (clang has no thread-local storage before iOS 9, and 3.12 had no fallback), libmpdec for 32-bit ARM. |
| **3D models** | assimp 5.4.3 with renpy-build's importers (glTF, STL), C++17 against the toolchain's libc++ headers with the templates instantiated in the app, so that it needs no more of the system's libc++ than iOS 5 has. rapidjson keeps no thread-local buffer before iOS 9 ([`patches/assimp`](patches/assimp)). |
| **One binary** | As in renpy-build, every Cython module of Ren'Py, CPython, SDL, FFmpeg, FreeType, HarfBuzz and the rest is linked statically into `RenPy`; Ren'Py's modules are registered through a generated inittab. |
| **No pyobjus** | Ren'Py's own iOS code asks iOS through pyobjus. Here the shell ([`app/shell/shell.m`](app/shell/shell.m)) puts what Ren'Py needs in the environment (the data directory, the device's idiom, its language) and in its `_renpy_ios` module (memory, URLs, background time, self-voicing through AVSpeechSynthesizer from iOS 7); `renpy.ios_shell` marks this port. |
| **A read-only bundle** | Ren'Py writes next to its scripts, so `renpy/common`, the launcher and the bundled games are copied into `Documents/RenPy` once per app version and run from there. Everything in Python is shipped as bytecode. |
| **OpenGL ES 2** | Every 32-bit iOS device stops at OpenGL ES 2 (ES 3 came with the 64-bit A7). Ren'Py's renderer asks for ES 3, then ES 2, and at ES 2 emits its shaders as GLSL ES 1.00 and does without the ES 3 calls and formats (renpy-w10m's work for the Lumias, `renpy.gles2`). |
| **The watchdog** | Ren'Py runs on the main thread, and compiling a game's scripts the first time takes minutes on an old CPU. iOS ends an app whose main thread stops answering, so while Python runs, a heartbeat pumps the run loop every half second. |
| **Leaving the screen** | The shell asks iOS for background time when the app resigns being active; Ren'Py saves, then tells the shell, which gives the time back. |
| **Every screen** | Launch images for every iPhone and iPad of iOS 7 to 13, and `UILaunchScreen` from iOS 14, give each device its own resolution, without a storyboard. |
| **Memory** | Devices have 256 MB to 1 GB. Ren'Py's image cache, 400 MB on a PC, is an eighth of the device's memory here. |
| **Pictures** | PNG, JPEG, WebP and AVIF, by what a file holds rather than by its name: games also ship AVIF and WebP pictures named `.png`. AVIF is libavif's and dav1d's, with NEON; an 8-bit 4:2:0 picture goes to RGB in integers (`patches/sdl3_image`), 1920x1080 in about 80 ms on an iPad 2. |
| **Movies** | FFmpeg with its NEON code. A device that falls behind a movie gets it decoded with less work (renpy-w10m's: first without the loop filter, then without frames nothing refers to). |

## Layout

```
app/shell/            the shell: main, the interpreter's setup, the _renpy_ios module (shell.m),
                      ios_main.py, Ren'Py's inittab, compat.c (__isOSVersionAtLeast for iOS 5)
app/launcher/         the launcher, a small Ren'Py game
app/Info.plist        the app's, with the version filled in by tools/stage.py
config/               configuration headers of SDL, FreeType, FriBidi and libjpeg-turbo
Makefile              the build (Theos): the slices, their SDKs, the app, the packages
theos/                one Theos static library per file (theos/libpython3_12.mk...)
sources.toml          the third-party sources: versions, hashes, patches
patches/<name>/       the port as git format-patch files over each release (renpy, python, sdl3, sdl3_image, ffmpeg)
tools/build.sh        the sources, tools/prepare.mk, then Theos (see the script)
tools/sources.py      downloads, checks and patches the sources (~/.cache/renpy-ios/src)
tools/prepare.mk      what Theos's build needs first: configures, FFmpeg, OpenSSL, the stage
tools/package.sh      the rootless deb and the ipa, after Theos's deb; the checks
tools/art.py          the icons and launch images, from art/icon-master.png
tools/stage.py        everything in the bundle but the executable, compiled to bytecode
tools/check-imports.py  every strong import of a slice, looked up in its cpu's first iOS
tools/check-signature.py  every slice's signatures: SHA-1 and SHA-256, XML and DER entitlements
tools/gen-*-mk.py     theos/libpython3_12.mk, librenpy.mk, libassimp.mk from the projects' own builds
tools/patch-tree.sh   a third-party tree to change patches in (work/src/<name>)
engine/renpy          the Ren'Py tree (not in this repo; see below)
build/                what the build makes; build/*.deb, build/RenPy.ipa
                      and build/RenPy-arm64.ipa (the 64-bit slice alone)
```

## Build

On Linux, or in WSL on Windows:

- **Theos** with its Linux toolchain (clang 11.1 for iOS, ldid) in `$THEOS` (`~/theos`).
- The iOS **5.1**, **6.1**, **7.1**, **9.3** and **16.5** SDKs in `$THEOS/sdks`.
- `cmake`, only to run [`tools/gen-assimp-mk.py`](tools/gen-assimp-mk.py) again.
- **Python 3.12** for the host, with the packages of [`tools/requirements.txt`](tools/requirements.txt)
  (Cython 3.3), at `~/.local/share/renpy-ios/host` or wherever `RENPY_IOS_HOSTPY` points.
- `make`, `git`, `curl`, `patch`, `zip` and `dpkg-deb`; Pillow for the host Python (the icons).

`tools/env.sh` lists the variables that move things.

Ren'Py itself is a worktree of a Ren'Py checkout at `engine/renpy`, with the port's patches on
top of the commit in `patches/renpy/BASE`:

```bash
git -C ../renpy worktree add ../renpy-ios/engine/renpy -b ios-port $(cat patches/renpy/BASE)
git -C engine/renpy am ../../patches/renpy/*.patch
```

Then build:

```bash
bash tools/build.sh
```

That fetches every source (checking each against its hash), makes what Theos needs first,
builds each library for both slices, links both, checks their imports and every signature, and
writes the two debs and the ipa into `build/`. The fourth part of the version goes up on every
build that changes the bundle. `bash tools/build.sh TARGET...` runs Theos's make with those
targets instead of `package` (`all`, `clean`...).

The patches: each third-party tree is a git repository whose release is tagged `pristine`, and
its patches are commits on top. `bash tools/patch-tree.sh sdl3` makes `work/src/sdl3`; commit
there, then `bash tools/patch-tree.sh --export sdl3` writes `patches/sdl3` and its list in
`sources.toml`. For Ren'Py, commit on `ios-port` in `engine/renpy`, then
`bash tools/export-renpy-patches.sh`.

## On the device

The debs are for jailbroken devices: install the one for the jailbreak with Cydia, Sileo or
Zebra, or over SSH with `dpkg -i` (the postinst runs `uicache`). The ipa installs with
TrollStore or AppSync as it is, or through a service that signs it again.

Logs, in `Documents/RenPy`:

- `renpy-ios.log`: the shell and the launcher; where the main thread is when it has stood still
  for 10 seconds, with the memory.
- `log.txt`: Ren'Py's own output. `traceback.txt` and `errors.txt` when it has an error to report.

For tests from a computer over SSH, in `Documents/RenPy`:

- `env.txt`: `NAME=value` lines put into the environment. `RENPY_IOS_GAME=tutorial` starts that
  game instead of the launcher; `RENPY_IOS_TEST_START=the_question` starts the launcher, then
  that game, as a tap would. `RENPY_IOS_TEST_IMPORT=wifi` opens the import screen with the
  page served, `=browse` the file browser, `=copy:PATH` copies the game's folder at `PATH` in.
- `screenshot.txt` (empty, or a number of seconds): the screen goes to `screenshot.png` that often.
- A file named `do.tap=X,Y` (fractions of the screen) is a tap there; `do.swipe=X0,Y0,X1,Y1` a
  finger drawn from one point to the other.

## Big games on small devices

An iPad 2 has 512 MB, and lets Ren'Py have about 270 of them; its CPU decodes a 720p VP9
movie at 15 to 30 frames a second. What the port does about it, for every game, without
changing one:

- **Movies by the H.264 hardware.** The launcher makes every game's movies over into H.264
  copies, on the device, with its hardware encoder (`app/shell/video.m`, in the background,
  from its start and after each import; the game's row shows the progress). A movie with a
  copy is decoded by the hardware (AVAssetReader), its sound still from the movie. Umineko's
  232 movies (29 minutes) took about 15 minutes, and 779 MB; its opening plays at 30 frames
  a second, every frame. A movie played without frame drops gets none.
- **Video memory.** Ren'Py's framebuffer is the game's size, not 4096x4096 with a depth
  buffer as big (142 MB); pictures are kept as textures at the size the screen shows them
  (`config.gl_texture_scale`).
- **Memory.** The archive indexes are kept compact (150,000 files: 94 to 37 MB); the JSON
  decoder shares strings and numbers and sizes lists exactly (Umineko's 26.7 MB script:
  158 to 111 MB); on the system's memory warning the images not on the screen go, Python
  collects its young garbage and malloc gives freed pages back.
- **Saves** take seconds, not tens of them: the rollback walk goes through plain lists and
  dicts directly, and saves are compressed at zlib's level 1 (Umineko: 15 s to 2.8 s).
- **Leaving the screen** (Home, a call) suspends Ren'Py as on Android: nothing is drawn with
  OpenGL ES off the screen, OpenGL's shader cache is kept out of the shared Library (iOS 6
  ended an app holding its lock), and the screen does not lock by itself while Ren'Py is on it.

## Limitations

- Run on an iPad 2 (iOS 6.1.3) and an iPhone 4 (iOS 7.1.2). On a 64-bit iPad with iOS 14.8 the
  releases up to 8.7.0.57 closed as they started: outside the sandbox, iOS 14 and later let an
  app use the GPU only when its entitlements name the GPU's drivers. They do now, and the
  64-bit ipa starts there. No other 64-bit device has been heard of yet.
- Movies inside .rpa archives, and H.264 movies (no H.264 decoder in this ffmpeg), get no
  hardware copy.
- Ren'Py draws over the whole screen, and knows nothing of the notch and the home indicator of
  the newest iPhones.
- No in-app purchases. Self-voicing needs iOS 7 or later.
- Without OES_texture_npot (PowerVR SGX), textures whose sides aren't powers of two have no
  mipmaps: `blur` draws its child unblurred, and a game shrunk well below its size looks grainier.

## License

The port -- the shell, the launcher, the build and the patches -- is under the GNU General
Public License, version 3 ([`LICENSE`](LICENSE)).

What it builds on keeps its own license, and its authors' notices stay in their files: Ren'Py
(MIT), SDL (zlib), CPython (PSF), FFmpeg and FriBidi (LGPL 2.1 or later), FreeType (the FreeType
License), HarfBuzz, libpng, libjpeg-turbo, libwebp, libavif, dav1d, zlib, bzip2, Brotli, assimp, libffi and six
(MIT- and BSD-style licenses), OpenSSL (Apache 2.0), certifi (MPL 2.0), SQLite and xz's liblzma
(public domain). All of them may be combined with GPLv3 code. Theos, the build system, is GPLv3.
