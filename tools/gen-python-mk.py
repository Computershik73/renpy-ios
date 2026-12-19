"""Writes theos/libpython3_12.mk: the sources of the interpreter and of its
built-in modules, with the flags each needs, as CPython's own Makefile has
them.

    python3 tools/gen-python-mk.py build/python/gen/Makefile > theos/libpython3_12.mk

The Makefile is the one tools/python-configure.sh leaves in build/python/gen
(tools/prepare.mk's armv7 configure): configure's, after makesetup added
the modules of tools/python-Setup.local. Run this again when that file or
the Python version changes, and commit the result: Theos reads the list
from theos/libpython3_12.mk, never from the Makefile.
"""

import re
import os
import shlex
import sys
from collections import OrderedDict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import theosmk  # noqa: E402

# LF lines on Windows too: the makefiles are read by make on Linux.
sys.stdout.reconfigure(newline="\n")

SRC = "${dep.python}"
GEN = "build/python/gen"

# Files configure's Makefile builds with defines of its own that come from
# the build machine (a git revision, install paths). Ren'Py's interpreter
# finds its library through PYTHONHOME, set by the shell, so the paths are
# empty.
SPECIAL = {
    "Modules/getbuildinfo.o": ['-DGITVERSION=""', '-DGITTAG=""', '-DGITBRANCH=""'],
    "Modules/getpath.o": [
        "-DPYTHONPATH=\"\"",
        "-DPREFIX=\"/\"",
        "-DEXEC_PREFIX=\"/\"",
        '-DVERSION="3.12"',
        "-DVPATH=\"\"",
        '-DPLATLIBDIR="lib"',
        "-DPYTHONFRAMEWORK=\"\"",
    ],
    "Python/sysmodule.o": ['-DABIFLAGS=""'],
    "Python/dynload_shlib.o": ['-DSOABI="cpython-312-darwin"'],
    "Python/getplatform.o": ['-DPLATFORM="darwin"'],
}

# Objects the Makefile lists that are not compiled here: the DTrace stubs.
SKIP = {"Python/pydtrace.o"}


def read_makefile(path):
    variables = {}
    rules = {}
    lines = open(path, encoding="utf-8").read().replace("\\\n", " ").splitlines()
    current = None
    for line in lines:
        if line.startswith("\t"):
            if current:
                rules.setdefault(current, []).append(line.strip())
            continue
        current = None
        m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*[:+]?=\s*(.*)$", line)
        if m and not re.match(r"^\S+\.o\s*:", line):
            variables[m.group(1)] = m.group(2).strip()
            continue
        m = re.match(r"^(\S+\.o)\s*:(?!=)([^;]*)(?:;(.*))?$", line)
        if m:
            current = m.group(1)
            # makesetup writes a module's recipe on the rule's own line,
            # after a semicolon.
            if m.group(3):
                rules.setdefault(current, []).append(m.group(3).strip())
    return variables, rules


def expand(text, variables, depth=0):
    if depth > 20:
        return text

    def one(m):
        name = m.group(1) or m.group(2)
        if name == "srcdir":
            return SRC
        return expand(variables.get(name, ""), variables, depth + 1)

    return re.sub(r"\$\(([A-Za-z_][A-Za-z0-9_]*)\)|\$\{([A-Za-z_][A-Za-z0-9_]*)\}", one, text)


def flags_of(obj, recipe, variables, base):
    """The -D and -I flags of an object's recipe beyond the base ones."""

    if obj in SPECIAL:
        return list(SPECIAL[obj])
    rv = []
    for line in recipe:
        if "$(CC)" not in line:
            continue
        text = expand(line, variables)
        try:
            words = shlex.split(text)
        except ValueError:
            continue
        for w in words:
            if (w.startswith("-D") or w.startswith("-I")) and w not in base and w not in rv:
                if w == "-I.":
                    continue
                rv.append(w)
    return rv


def main():
    variables, rules = read_makefile(sys.argv[1])
    variables["srcdir"] = SRC

    objs = expand("$(LIBRARY_OBJS)", variables).split()
    base = set(expand("$(PY_CORE_CFLAGS)", variables).split())

    core = OrderedDict()  # flags tuple -> [sources]
    modules = OrderedDict()
    seen = set()
    for obj in objs:
        if obj in seen or obj in SKIP:
            continue
        seen.add(obj)
        c = obj[:-2] + ".c"
        if obj == "Modules/config.o":
            src = f"{GEN}/config.c"
        elif obj.startswith("Python/deepfreeze/"):
            src = f"{GEN}/{c}"
        else:
            src = f"{SRC}/{c}"
        flags = flags_of(obj, rules.get(obj, []), variables, base)
        builtin = any("$(PY_BUILTIN_MODULE_CFLAGS)" in line for line in rules.get(obj, []))
        if builtin:
            flags = [f for f in flags if f != "-DPy_BUILD_CORE_BUILTIN"]
            modules.setdefault(tuple(flags), []).append(src)
        else:
            core.setdefault(tuple(flags), []).append(src)

    cflags = [
        "-O2",
        "-fno-strict-overflow",
        "-std=c11",
        "-fvisibility=hidden",
        "-Werror=implicit-function-declaration",
        "-Wno-unused-parameter",
        "-Wno-missing-field-initializers",
        "-Wno-unreachable-code",
        "-DNDEBUG",
        "-Ibuild/python/${slice}",
        f"-I{GEN}",
        f"-I{SRC}/Include",
        f"-I{SRC}/Include/internal",
        f"-I{GEN}/Python",
        "-I${PREFIX}/include",
        "-Ibuild/gen/include",
    ]
    groups = [(files, ["-DPy_BUILD_CORE"] + list(flags)) for flags, files in core.items()]
    groups += [(files, ["-DPy_BUILD_CORE_BUILTIN"] + list(flags)) for flags, files in modules.items()]

    comment = [
        "Generated by tools/gen-python-mk.py from the Makefile configure makes for",
        "iOS (tools/python-configure.sh); do not edit by hand.",
        "",
        "CPython 3.12: the interpreter and the modules built into it",
        "(tools/python-Setup.local), with the flags CPython's own Makefile gives",
        "each. pyconfig.h is each slice's own (build/python/<slice>), what the",
        "host Python generates the same for both (build/python/gen).",
    ]
    sys.stdout.write(theosmk.library("libpython3_12", comment, cflags, groups))


main()
