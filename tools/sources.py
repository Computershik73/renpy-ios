"""The third-party sources (sources.toml): each downloaded once, checked,
unpacked and patched, where Theos and the scripts find it.

    python3 tools/sources.py

For each [name] it makes $RENPY_IOS_SRC/<name>-<sha8> (sha8: the first 8 of
the archive's SHA-256): the archive's contents, `strip` leading directories
off, with `patches` applied in order (patch -p1). A source whose patches
changed is unpacked and patched again. It then writes

    build/theos/sources.mk   SRC_<name> := <directory>, for the Makefile
    build/sources.sh         export SRC_<name>=<directory>, for the scripts

Archives are kept in $RENPY_IOS_CACHE/downloads.

    python3 tools/sources.py --pristine NAME DIR

unpacks one source into DIR without its patches (tools/patch-tree.sh).
"""

import hashlib
import os
import shutil
import subprocess
import sys
import tarfile
import tomllib
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CACHE = Path(os.environ.get("RENPY_IOS_CACHE", Path.home() / ".cache" / "renpy-ios"))
SRC = Path(os.environ.get("RENPY_IOS_SRC", CACHE / "src"))
DOWNLOADS = CACHE / "downloads"


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def download(name, spec):
    archive = DOWNLOADS / (spec["sha256"][:16] + "-" + spec["url"].rsplit("/", 1)[1])
    if archive.exists() and sha256_of(archive) == spec["sha256"]:
        return archive

    DOWNLOADS.mkdir(parents=True, exist_ok=True)
    print(f"    {name}: downloading {spec['url']}", flush=True)
    part = archive.with_suffix(archive.suffix + ".part")
    # curl follows sourceforge's redirects and retries; Python's urllib is
    # the fallback where there is no curl.
    if shutil.which("curl"):
        subprocess.run(["curl", "-fsSL", "--retry", "3", "-o", str(part), spec["url"]], check=True)
    else:
        with urllib.request.urlopen(spec["url"]) as r, open(part, "wb") as f:
            shutil.copyfileobj(r, f)

    got = sha256_of(part)
    if got != spec["sha256"]:
        part.unlink()
        sys.exit(f"{name}: {spec['url']} has SHA-256 {got}, not {spec['sha256']}")
    part.rename(archive)
    return archive


def members_stripped(names, strip):
    """(name in the archive, path it is unpacked to) for each member."""
    for n in names:
        parts = [p for p in n.split("/") if p not in ("", ".")]
        if len(parts) <= strip:
            continue
        rel = parts[strip:]
        if any(p == ".." for p in rel):
            sys.exit(f"{n}: a path outside the source")
        yield n, "/".join(rel)


def unpack(archive, dest, strip):
    if zipfile.is_zipfile(archive):
        with zipfile.ZipFile(archive) as z:
            for name, rel in members_stripped(z.namelist(), strip):
                target = dest / rel
                if name.endswith("/"):
                    target.mkdir(parents=True, exist_ok=True)
                    continue
                target.parent.mkdir(parents=True, exist_ok=True)
                with z.open(name) as src, open(target, "wb") as out:
                    shutil.copyfileobj(src, out)
        return

    with tarfile.open(archive) as t:
        members = {m.name: m for m in t.getmembers()}
        for name, rel in members_stripped(members, strip):
            m = members[name]
            m.name = rel
            if m.islnk():
                # A hard link names its target by the archive's path.
                m.linkname = "/".join(m.linkname.split("/")[strip:])
            t.extract(m, dest, filter="tar")


def patches_key(spec):
    h = hashlib.sha256()
    for p in spec.get("patches", []):
        h.update(p.encode() + b"\0" + (ROOT / p).read_bytes())
    return h.hexdigest()


def prepare(name, spec):
    dest = SRC / f"{name}-{spec['sha256'][:8]}"
    stamp = dest / ".renpy-ios-source"
    key = patches_key(spec)
    if stamp.exists() and stamp.read_text().strip() == key:
        return dest

    archive = download(name, spec)
    if dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True)
    print(f"    {name}: unpacking", flush=True)
    unpack(archive, dest, spec.get("strip", 0))

    for p in spec.get("patches", []):
        print(f"    {name}: {Path(p).name}", flush=True)
        with open(ROOT / p, "rb") as f:
            subprocess.run(["patch", "-p1", "-s", "-N", "--no-backup-if-mismatch"], stdin=f, cwd=dest, check=True)

    stamp.write_text(key + "\n")
    return dest


def main():
    specs = tomllib.loads((ROOT / "sources.toml").read_text(encoding="utf-8"))

    if sys.argv[1:2] == ["--pristine"]:
        name, dest = sys.argv[2], Path(sys.argv[3])
        dest.mkdir(parents=True, exist_ok=True)
        unpack(download(name, specs[name]), dest, specs[name].get("strip", 0))
        return
    dirs = {name: prepare(name, spec) for name, spec in specs.items()}

    (ROOT / "build" / "theos").mkdir(parents=True, exist_ok=True)
    mk = ["# Written by tools/sources.py: where each source in sources.toml is."]
    sh = ["# Written by tools/sources.py: where each source in sources.toml is."]
    for name, d in dirs.items():
        mk.append(f"SRC_{name} := {d}")
        sh.append(f"export SRC_{name}={d}")
    (ROOT / "build" / "theos" / "sources.mk").write_text("\n".join(mk) + "\n")
    (ROOT / "build" / "sources.sh").write_text("\n".join(sh) + "\n")


main()
