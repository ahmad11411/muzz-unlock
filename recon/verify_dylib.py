#!/usr/bin/env python3
"""Validate a built dylib without any Apple tooling.

Checks: Mach-O 64-bit, arm64, dylib filetype, LC_BUILD_VERSION platform ios,
and that no external libraries are required (dynamic_lookup only).

usage: python recon/verify_dylib.py out/MuzzUnlock.dylib
"""
import struct
import sys

MH_MAGIC_64 = 0xFEEDFACF
MH_DYLIB = 6
LC_BUILD_VERSION = 0x32
LC_LOAD_DYLIB = 0x0C

CPU_NAMES = {12: "arm", 0x0100000C: "arm64", 0x01000007: "x86_64"}


def main(path):
    d = open(path, "rb").read()
    ok = True

    magic = struct.unpack_from("<I", d, 0)[0]
    if magic != MH_MAGIC_64:
        print(f"FAIL magic {magic:#x} — not a thin 64-bit Mach-O")
        return 1
    print(f"ok   mach-o 64-bit ({len(d)} bytes)")

    cputype = struct.unpack_from("<i", d, 4)[0]
    cpusub = struct.unpack_from("<i", d, 8)[0]
    filetype = struct.unpack_from("<I", d, 12)[0]
    print(f"ok   cputype={CPU_NAMES.get(cputype & 0xFFFFFFFF, hex(cputype))} sub={cpusub}")

    if CPU_NAMES.get(cputype & 0xFFFFFFFF) != "arm64":
        print("FAIL not arm64")
        ok = False
    if filetype != MH_DYLIB:
        print(f"FAIL filetype={filetype} (want {MH_DYLIB}, MH_DYLIB)")
        ok = False
    else:
        print("ok   filetype = MH_DYLIB")

    ncmds = struct.unpack_from("<I", d, 16)[0]
    off = 32
    libs = []
    platform = None
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", d, off)
        if cmd == LC_BUILD_VERSION:
            plat, minos = struct.unpack_from("<II", d, off + 8)
            platform = plat
            print(f"ok   LC_BUILD_VERSION platform={plat} minos={minos:#x}")
        elif cmd == LC_LOAD_DYLIB:
            name_off = struct.unpack_from("<I", d, off + 8)[0]
            end = d.find(b"\x00", off + name_off)
            libs.append(d[off + name_off:end].decode("utf-8", "ignore"))
        off += cmdsize

    if platform != 2:
        print(f"WARN platform={platform} (2 = iOS)")
    if libs:
        print("warn links against:", ", ".join(libs))
    else:
        print("ok   no linked libraries (pure dynamic_lookup)")

    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
