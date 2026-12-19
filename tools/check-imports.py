"""Checks that iOS 5 has everything the app imports.

    python3 tools/check-imports.py build/armv7/RenPy [SDK]

The code is compiled against newer headers than iOS 5's (SDL's UIKit code
against the iOS 9.3 SDK) and linked against the iOS 6.1 SDK. A function or
class a newer system added is fine when it is imported weakly -- the code
checks for it before it uses it, and dyld leaves it NULL on iOS 5 -- but a
strong import of something iOS 5 lacks stops the app at launch ("dyld:
Symbol not found"). So every strong import is looked for among the exports
of the library it comes from, in the oldest SDK of the binary's cpu (armv7:
iOS 5.1, arm64: iOS 7.1), whose libraries are the system's own; and every
library it loads must be there. Exits 1, naming them, if any is missing.
"""

import glob
import os
import re
import subprocess
import sys

TC = os.environ.get("RENPY_IOS_TC", os.path.expanduser("~/theos/toolchain/linux/iphone/bin"))
NM = os.path.join(TC, "nm")


def exports(sdk, path, arch, seen=None):
    """
    What a library of the SDK exports for `arch`, by its export trie, with
    what it re-exports: by another name (libsystem_c's memcpy is
    libsystem_platform's _platform_memmove), and whole libraries
    (LC_REEXPORT_DYLIB: iOS 7's AVFoundation re-exports libAVFAudio).
    """

    seen = set() if seen is None else seen
    if path in seen or not os.path.exists(path):
        return set()
    seen.add(path)

    rv = set()
    objdump = os.path.join(TC, "llvm-objdump")
    out = subprocess.run([objdump, "--macho", "--exports-trie", f"--arch={arch}", path],
                         capture_output=True, text=True).stdout
    for line in out.splitlines():
        m = re.match(r"\s*(?:0x[0-9A-Fa-f]+|\[[^\]]*\])(?:\s+\[[^\]]*\])*\s+(\S+)", line)
        if m:
            rv.add(m.group(1))

    commands = subprocess.run([os.path.join(TC, "otool"), "-arch", arch, "-l", path],
                              capture_output=True, text=True).stdout
    for block in commands.split("Load command")[1:]:
        if "LC_REEXPORT_DYLIB" in block:
            m = re.search(r"name (\S+)", block)
            if m:
                rv |= exports(sdk, sdk + m.group(1), arch, seen)
    return rv


def library_files(sdk, name):
    """The SDK files whose exports a library name of nm -m stands for."""

    if name == "libSystem":
        return [os.path.join(sdk, "usr/lib/libSystem.B.dylib")]
    if name.startswith("lib"):
        found = glob.glob(os.path.join(sdk, "usr/lib", name + "*.dylib"))
        return sorted(found, key=len)[:1]
    for base in ("System/Library/Frameworks", "System/Library/PrivateFrameworks"):
        path = os.path.join(sdk, base, name + ".framework", name)
        if os.path.exists(path):
            return [path]
    return []


def main():
    binary = sys.argv[1]
    sdk = sys.argv[2] if len(sys.argv) > 2 else os.environ["RENPY_IOS_SDK_OLD"]
    version = re.search(r"iPhoneOS([0-9.]+)\.sdk", sdk)
    version = version.group(1) if version else sdk

    # The one cpu of a thin binary.
    info = subprocess.run(["file", binary], capture_output=True, text=True).stdout
    arch = "arm64" if "arm64" in info else "armv7"

    # Every library the binary loads must be there too.
    loads = subprocess.run([os.path.join(TC, "otool"), "-L", binary], capture_output=True, text=True).stdout
    missing_dylibs = []
    for line in loads.splitlines()[1:]:
        path = line.strip().split(" (")[0]
        if path.startswith("/") and not os.path.exists(sdk + path) and not glob.glob(sdk + path + ".tbd"):
            missing_dylibs.append(path)

    out = subprocess.run([NM, "-u", "-m", binary], capture_output=True, text=True, check=True).stdout
    imports = {}
    weak = 0
    for line in out.splitlines():
        m = re.match(r"\s*\(undefined\) (weak )?external (\S+) \(from (\S+)\)", line)
        if not m:
            m = re.match(r"\s*\(undefined\) (weak )?external (\S+) \(dynamically looked up\)", line)
            if m:
                if not m.group(1):
                    print(f"strong dynamic lookup: {m.group(2)}")
                weak += 1
            continue
        if m.group(1):
            weak += 1
            continue
        imports.setdefault(m.group(3), []).append(m.group(2))

    missing = [f"{p}: loaded, and not in iOS {version}" for p in missing_dylibs]
    for lib, symbols in sorted(imports.items()):
        files = library_files(sdk, lib)
        if not files:
            missing.append(f"{lib}: not in the iOS {version} SDK at all ({len(symbols)} symbols)")
            continue
        have = set()
        for f in files:
            have |= exports(sdk, f, arch)
        for s in symbols:
            if s not in have:
                missing.append(f"{lib}: {s}")

    count = sum(len(v) for v in imports.values())
    if missing:
        print(f"{binary} ({arch}): {len(missing)} problems, of {count} strong imports, in iOS {version}:")
        for m in missing:
            print("    " + m)
        sys.exit(1)

    print(f"ok: {binary} ({arch}): {count} strong imports, all in iOS {version} ({weak} weak ones looked up at launch)")


main()
