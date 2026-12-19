"""Theos makefiles for the port's static libraries (theos/*.mk).

Each library is an instance of Theos's library.mk, static and not installed
(it is linked into the app, not packaged): its sources, the flags all of
them take, and the flags of each group of them. The libraries
are compiled for each slice against the slice's oldest SDK unless their
flags say otherwise (the Makefile's SLICE_CFLAGS), and linked into the app
by path (the Makefile).

Flags and file names are written as the compiler is to get them, with the
port's placeholders:

    ${dep.NAME}   a source of sources.toml       -> $(SRC_NAME)
    ${slice}      the slice being built          -> $(THEOS_CURRENT_ARCH)
    ${PREFIX}     build/<slice>                  -> build/$(THEOS_CURRENT_ARCH)
    ${SDK_C}, ${SDK_UI}, ${SDK_LINK}, ${TC}      -> the Makefile's

make expands those; every flag also goes through the shell, so one with a
quote, a space or < > in it is quoted.
"""

import re

_PLACEHOLDER = re.compile(r"\$\{([^}]+)\}")
_SHELL_SPECIAL = re.compile(r"""[\s"'\\<>|&;()*?!`~{}\[\]]""")


def make_ref(name):
    if name.startswith("dep."):
        return f"$(SRC_{name[4:]})"
    if name == "slice":
        return "$(THEOS_CURRENT_ARCH)"
    if name == "PREFIX":
        return "build/$(THEOS_CURRENT_ARCH)"
    return f"$({name})"


def make_text(s):
    """`s` with its placeholders as make references, and make's own $ and #
    escaped everywhere else."""

    out = []
    pos = 0
    for m in _PLACEHOLDER.finditer(s):
        out.append(s[pos:m.start()].replace("$", "$$").replace("#", "\\#"))
        out.append(make_ref(m.group(1)))
        pos = m.end()
    out.append(s[pos:].replace("$", "$$").replace("#", "\\#"))
    return "".join(out)


def flag(f):
    """One compiler argument, for a make recipe's shell."""

    literal = _PLACEHOLDER.sub("", f)
    text = make_text(f)
    if _SHELL_SPECIAL.search(literal):
        return "'" + text.replace("'", "'\\''") + "'"
    return text


def flags(fs):
    return " ".join(flag(f) for f in fs)


def instance_name(output):
    """The instance for a library written to `output` (libz.a -> libz; a dot
    in the name, as libpython3.12's, becomes _)."""

    base = output.rsplit("/", 1)[-1]
    if base.endswith(".a"):
        base = base[:-2]
    return base.replace(".", "_")


def library(instance, comment, cflags, groups):
    """
    The makefile for one static library.

    `comment` is its description, lines without the leading '#'.
    `cflags` are the flags every source takes.
    `groups` are (files, flags): sources and the flags they take besides.
    """

    lines = [("# " + c).rstrip() for c in comment]
    lines += [
        "",
        f"LIBRARY_NAME += {instance}",
        f"{instance}_LINKAGE_TYPE = static",
        f"{instance}_INSTALL = 0",
        f"{instance}_USE_MODULES = 0",
        f"{instance}_CFLAGS = $(SLICE_CFLAGS) {flags(cflags)}".rstrip(),
        f"{instance}_FILES =",
    ]

    for files, _gflags in groups:
        for f in files:
            lines.append(f"{instance}_FILES += {make_text(f)}")

    n = 0
    for files, gflags in groups:
        if not gflags:
            continue
        n += 1
        var = f"{instance}_G{n}"
        lines += ["", f"{var} = {flags(gflags)}"]
        for f in files:
            lines.append(f"{make_text(f)}_CFLAGS = $({var})")

    return "\n".join(lines) + "\n"
