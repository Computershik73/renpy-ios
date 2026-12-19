"""Checks that every slice of a Mach-O carries the signatures every iOS from
5 to 26 asks for.

    python3 tools/check-signature.py FILE [--entitlements] [--slices armv7,arm64]

The app is pseudo-signed by ldid (Theos's codesign, tools/package.sh). One signature
does not suit every iOS:

- iOS 5 to 10 read the CodeDirectory in slot 0 only, and know SHA-1 only:
  slot 0 must be a SHA-1 CodeDirectory.
- iOS 11 and later prefer a SHA-256 CodeDirectory, an alternate one (slot
  0x1000 and up); iOS 15 and later (and every arm64e device) refuse a
  binary that has only SHA-1.
- iOS 15 and later read the entitlements in DER (slot 7) besides the XML
  ones (slot 5): a binary with XML entitlements and no DER copy does not
  start. Both must say the same, and the CodeDirectories must hash both.

With --entitlements, both entitlement blobs must be there. Exits 1, naming
what is missing, if a slice falls short.
"""

import hashlib
import struct
import sys

FAT_MAGIC = 0xCAFEBABE
MH_MAGIC = 0xFEEDFACE
MH_MAGIC_64 = 0xFEEDFACF
LC_CODE_SIGNATURE = 0x1D

CSMAGIC_EMBEDDED_SIGNATURE = 0xFADE0CC0
CSMAGIC_CODEDIRECTORY = 0xFADE0C02
CSMAGIC_EMBEDDED_ENTITLEMENTS = 0xFADE7171
CSMAGIC_EMBEDDED_DER_ENTITLEMENTS = 0xFADE7172

CPU = {12: "armv7", 0x0100000C: "arm64"}
HASHES = {1: "sha1", 2: "sha256", 3: "sha256-truncated", 4: "sha384"}


def slices(data):
    magic = struct.unpack(">I", data[:4])[0]
    if magic == FAT_MAGIC:
        n = struct.unpack(">I", data[4:8])[0]
        for i in range(n):
            cputype, sub, off, size, align = struct.unpack(">IIIII", data[8 + 20 * i : 28 + 20 * i])
            yield CPU.get(cputype, hex(cputype)), data[off : off + size]
    else:
        cputype = struct.unpack("<I", data[4:8])[0]
        yield CPU.get(cputype, hex(cputype)), data


def code_signature(macho):
    magic = struct.unpack("<I", macho[:4])[0]
    is64 = magic == MH_MAGIC_64
    ncmds = struct.unpack("<I", macho[16:20])[0]
    off = 32 if is64 else 28
    for _ in range(ncmds):
        cmd, size = struct.unpack("<II", macho[off : off + 8])
        if cmd == LC_CODE_SIGNATURE:
            dataoff, datasize = struct.unpack("<II", macho[off + 8 : off + 16])
            return macho[dataoff : dataoff + datasize]
        off += size
    return None


def special_hash(cd, slot):
    """The hash a CodeDirectory keeps for special slot `slot` (5, 7...)."""

    hashoff, _ident, nspecial = struct.unpack(">III", cd[16:28])
    hashsize = cd[36]
    if slot > nspecial:
        return None
    start = hashoff - slot * hashsize
    return cd[start : start + hashsize]


def check_slice(arch, macho, need_entitlements):
    problems = []
    sig = code_signature(macho)
    if sig is None:
        return ["no code signature"], []

    magic, _length, count = struct.unpack(">III", sig[:12])
    if magic != CSMAGIC_EMBEDDED_SIGNATURE:
        return [f"signature magic {magic:#x}"], []

    blobs = {}
    for i in range(count):
        btype, boff = struct.unpack(">II", sig[12 + 8 * i : 20 + 8 * i])
        bmagic, blen = struct.unpack(">II", sig[boff : boff + 8])
        blobs[btype] = (bmagic, sig[boff : boff + blen])

    cds = []
    for btype, (bmagic, blob) in sorted(blobs.items()):
        if bmagic == CSMAGIC_CODEDIRECTORY:
            version = struct.unpack(">I", blob[8:12])[0]
            hash_type = blob[37]
            cds.append((btype, HASHES.get(hash_type, hash_type), version, blob))

    seen = [f"slot {t:#x}: CodeDirectory {h} v{v:#x}" for t, h, v, _ in cds]

    primary = [c for c in cds if c[0] == 0]
    if not primary or primary[0][1] != "sha1":
        problems.append("slot 0 is not a SHA-1 CodeDirectory (iOS 5-10 read no other)")
    if not any(c[0] >= 0x1000 and c[1] == "sha256" for c in cds):
        problems.append("no SHA-256 CodeDirectory in an alternate slot (iOS 15 and later need it)")

    xml = blobs.get(5)
    der = blobs.get(7)
    if xml:
        seen.append(f"slot 0x5: entitlements, XML, {len(xml[1]) - 8} bytes")
    if der:
        seen.append(f"slot 0x7: entitlements, DER, {len(der[1]) - 8} bytes")
    if need_entitlements and not xml:
        problems.append("no XML entitlements")
    if xml and not der:
        problems.append("XML entitlements without the DER copy iOS 15 and later read")

    # Each CodeDirectory must hash the entitlement blobs it is shipped with.
    for t, h, _v, cd in cds:
        algo = {"sha1": hashlib.sha1, "sha256": hashlib.sha256}.get(h)
        if not algo:
            continue
        for slot, blob in ((5, xml), (7, der)):
            if not blob:
                continue
            want = special_hash(cd, slot)
            got = algo(blob[1]).digest()[: len(want or b"")]
            if want != got:
                problems.append(f"the {h} CodeDirectory does not hash the blob of slot {slot}")

    return problems, seen


def main():
    path = sys.argv[1]
    need_entitlements = "--entitlements" in sys.argv
    want = None
    if "--slices" in sys.argv:
        want = set(sys.argv[sys.argv.index("--slices") + 1].split(","))

    data = open(path, "rb").read()
    failed = False
    found = set()
    for arch, macho in slices(data):
        found.add(arch)
        problems, seen = check_slice(arch, macho, need_entitlements)
        print(f"{path} {arch}: " + "; ".join(seen))
        for p in problems:
            print(f"    {arch}: {p}")
            failed = True

    if want is not None and found != want:
        print(f"    slices {sorted(found)}, not {sorted(want)}")
        failed = True

    if failed:
        sys.exit(1)
    print("ok: SHA-1 in slot 0, SHA-256 beside it" + (", entitlements in XML and DER" if need_entitlements else ""))


main()
