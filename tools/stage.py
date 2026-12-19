"""The stage (tools/prepare.mk): everything the app's bundle holds but its
executable, in build/stage/RenPy.app, run with the host Python 3.12:

    python3.12 tools/stage.py PYTHON_SRC SIX_DIR CERTIFI_DIR

    Info.plist                the app's, with the version filled in
    lib/python3.12/           the standard library, six and certifi, as .pyc
    renpy.pyc ios_main.pyc    Ren'Py's launcher script, the shell's entry
    renpy/                    Ren'Py's packages as .pyc, renpy/common as is
    launcher/                 the app's launcher, a small Ren'Py game
    games/<name>/             games that come with the app (copied to the
                              data directory on first start: ios_main.py)

The bundle is read-only on the device, so nothing could be compiled there,
and compiling the standard library at every start would take seconds on an
old CPU: every module is shipped as a sourceless .pyc, compiled here by the
host Python (which must be 3.12, as the interpreter is), with unchecked
hashes, so the interpreter never looks for a source to compare against.

RENPY_IOS_GAMES names the games to bundle, directories of the Ren'Py tree
or absolute paths separated by colons (default: the_question:tutorial).
The fourth part of the version, app/build-number.txt, goes up on every
build, so that every package installs over the last.
"""

import os
import py_compile
import re
import shutil
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RENPY = ROOT / "engine" / "renpy"
STAGE = ROOT / "build" / "stage" / "RenPy.app"

# Parts of the standard library a game on a phone has no use for, or that
# need modules this build does not have.
STDLIB_EXCLUDE_DIRS = {
    "__pycache__", "test", "tests", "idle_test", "idlelib", "tkinter", "turtledemo", "ensurepip", "venv",
    "lib2to3", "pydoc_data", "site-packages", "msilib", "curses", "dbm",
}
STDLIB_EXCLUDE_FILES = {"turtle.py", "antigravity.py", "__phello__", "__hello__.py"}

SKIP_DIRS = {"__pycache__", ".git", "tmp", "cache", "saves"}


def compile_tree(src, dest, exclude_dirs=frozenset(), exclude_files=frozenset(), display_root=""):
    jobs = []
    for dirpath, dirnames, filenames in os.walk(src):
        dirnames[:] = [d for d in dirnames if d not in exclude_dirs]
        rel = Path(dirpath).relative_to(src)
        for fn in filenames:
            if not fn.endswith(".py") or fn in exclude_files:
                continue
            s = Path(dirpath) / fn
            d = Path(dest) / rel / (fn[:-3] + ".pyc")
            if d.exists() and d.stat().st_mtime >= s.stat().st_mtime:
                continue
            jobs.append((s, d, (Path(display_root) / rel / fn).as_posix()))

    def one(job):
        s, d, display = job
        d.parent.mkdir(parents=True, exist_ok=True)
        try:
            py_compile.compile(str(s), cfile=str(d), dfile=display, doraise=True,
                               invalidation_mode=py_compile.PycInvalidationMode.UNCHECKED_HASH)
        except py_compile.PyCompileError as e:
            print(f"    skipped {display}: {e.msg.splitlines()[0] if e.msg else e}")

    with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as ex:
        list(ex.map(one, jobs))
    return len(jobs)


def copy_tree(src, dst, skip_dirs=SKIP_DIRS, skip_ext=()):
    n = 0
    for dirpath, dirnames, filenames in os.walk(src):
        dirnames[:] = [d for d in dirnames if d not in skip_dirs]
        rel = Path(dirpath).relative_to(src)
        for fn in filenames:
            if fn.endswith(tuple(skip_ext)):
                continue
            d = Path(dst) / rel / fn
            s = Path(dirpath) / fn
            if d.exists() and d.stat().st_mtime >= s.stat().st_mtime:
                continue
            d.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(s, d)
            n += 1
    return n


def renpy_version():
    """
    vc_version.py, as distribute.py writes it: the version from git,
    here, so that Ren'Py on the device -- which can run no git -- does not
    ask for it. Returns the version.
    """

    import importlib.util
    import subprocess
    import types

    spec = importlib.util.spec_from_file_location("renpy_ios_versions", RENPY / "renpy" / "versions.py")
    versions = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(versions)

    # engine/renpy is a worktree of a checkout on Windows, which git in WSL
    # can't follow (its .git names C:/...): Windows' git is asked then, and
    # the top level it gives is turned into the WSL path.
    git = "git"
    if subprocess.run(["git", "-C", str(RENPY), "rev-parse"], capture_output=True).returncode:
        git = "/mnt/c/Program Files/Git/cmd/git.exe"

    def check_output(args, **kwargs):
        kwargs.pop("creationflags", None)
        if args and args[0] == "git":
            args = [git, *args[1:]]
        out = subprocess.check_output(args, **kwargs)
        if git != "git" and args[1:] == ["rev-parse", "--show-toplevel"]:
            out = subprocess.check_output(["wslpath", "-u", out.strip()], encoding="utf-8")
        return out

    versions.subprocess = types.SimpleNamespace(check_output=check_output, CREATE_NO_WINDOW=0)
    # Written to build/gen, not into Ren'Py's tree: a file the step writes
    # among its own inputs would make it stale at the next build. main()
    # compiles it into the bundle over the tree's own.
    cwd = os.getcwd()
    os.chdir(RENPY)
    try:
        rv = versions.get_git_version()
    finally:
        os.chdir(cwd)

    gen = ROOT / "build" / "gen" / "vc_version.py"
    gen.parent.mkdir(parents=True, exist_ok=True)
    lines = [f"branch = {rv['branch']!r}"]
    if rv["dirty"]:
        lines.append("dirty = True")
    lines += [
        f"official = {rv['official']}",
        f"nightly = {rv['nightly']}",
        f"version = {rv['version'].split('+')[0]!r}",
        f"version_name = {rv['name']!r}",
    ]
    gen.write_text("\n".join(lines) + "\n", encoding="utf-8")

    return rv["version"]


def games():
    wanted = os.environ.get("RENPY_IOS_GAMES", "the_question:tutorial")
    rv = []
    for g in wanted.split(":"):
        if not g:
            continue
        p = Path(g)
        if not p.is_absolute():
            p = RENPY / g
        if not (p / "game").is_dir():
            sys.exit(f"{p} is not a Ren'Py game (no game/ directory)")
        rv.append(p)
    return rv


def info_plist(version):
    counter = ROOT / "app" / "build-number.txt"
    build = int(counter.read_text().strip() or 0) + 1 if counter.exists() else 1
    counter.write_text(f"{build}\n")

    short = ".".join(version.split(".")[:3])
    text = (ROOT / "app" / "Info.plist").read_text(encoding="utf-8")
    text = text.replace("@SHORT_VERSION@", short).replace("@VERSION@", f"{short}.{build}")
    (STAGE / "Info.plist").write_text(text, encoding="utf-8")
    print(f"    Ren'Py {version}, app version {short}.{build}")

    # The app's version, for the packages (the Makefile's PACKAGE_VERSION).
    (STAGE.parent / "version").write_text(f"{short}.{build}\n", encoding="utf-8")


def main():
    python_src = Path(sys.argv[1])
    six_dir = Path(sys.argv[2])
    certifi_dir = Path(sys.argv[3])

    if sys.version_info[:2] != (3, 12):
        sys.exit("tools/stage.py needs Python 3.12, the interpreter's version")

    STAGE.mkdir(parents=True, exist_ok=True)

    version = renpy_version()
    info_plist(version)

    lib = STAGE / "lib" / "python3.12"
    n = compile_tree(python_src / "Lib", lib, STDLIB_EXCLUDE_DIRS, STDLIB_EXCLUDE_FILES)
    print(f"    standard library: {n} module(s) compiled")
    compile_tree(six_dir, lib / "site-packages", {"__pycache__"}, display_root="site-packages")

    # certifi: the certificates ssl checks servers against. The shell points
    # SSL_CERT_FILE at its cacert.pem.
    compile_tree(certifi_dir / "certifi", lib / "site-packages" / "certifi", {"__pycache__"},
                 display_root="site-packages/certifi")
    copy_tree(certifi_dir / "certifi", lib / "site-packages" / "certifi", skip_ext=(".py",))

    # Ren'Py's Python, compiled; renpy/common copied as it is.
    n = compile_tree(RENPY / "renpy", STAGE / "renpy", SKIP_DIRS | {"common"}, display_root="renpy")
    py_compile.compile(str(ROOT / "build" / "gen" / "vc_version.py"), cfile=str(STAGE / "renpy" / "vc_version.pyc"),
                       dfile="renpy/vc_version.py", doraise=True,
                       invalidation_mode=py_compile.PycInvalidationMode.UNCHECKED_HASH)
    print(f"    renpy: {n} module(s) compiled")
    copy_tree(RENPY / "renpy" / "common", STAGE / "renpy" / "common", skip_ext=(".rpyc", ".rpymc"))
    compile_tree(RENPY, STAGE, set(os.listdir(RENPY)), {f for f in os.listdir(RENPY) if f != "renpy.py"})
    compile_tree(ROOT / "app" / "shell", STAGE, {"__pycache__"})

    copy_tree(ROOT / "app" / "launcher", STAGE / "launcher", skip_ext=(".rpyc", ".rpymc", ".bak"))
    for g in games():
        n = copy_tree(g, STAGE / "games" / g.name, skip_ext=(".rpyc", ".rpymc", ".bak"))
        if n:
            print(f"    game {g.name}: {n} file(s)")


main()
