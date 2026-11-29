#!/usr/bin/env python3
"""Map ObjC selectors to the classes that implement them in a Mach-O.

Walks __objc_classlist -> class_t -> class_ro_t -> method_list_t so we know
exactly which classes a selector sweep will hit.

usage: python recon/objc_map.py <macho> [selector-substring ...]
"""
import struct
import sys

MH_MAGIC_64 = 0xFEEDFACF
LC_SEGMENT_64 = 0x19


class MachO:
    def __init__(self, path):
        self.d = open(path, "rb").read()
        if struct.unpack_from("<I", self.d, 0)[0] != MH_MAGIC_64:
            raise SystemExit("not thin 64-bit mach-o")
        self.segments = []   # (vmaddr, vmsize, fileoff, filesize)
        self.sections = {}   # name -> (addr, size, fileoff)
        self.image_base = 0
        ncmds = struct.unpack_from("<I", self.d, 16)[0]
        off = 32
        for _ in range(ncmds):
            cmd, cmdsize = struct.unpack_from("<II", self.d, off)
            if cmd == LC_SEGMENT_64:
                vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<QQQQ", self.d, off + 24)
                self.segments.append((vmaddr, vmsize, fileoff, filesize))
                if self.image_base == 0 or vmaddr < self.image_base:
                    self.image_base = vmaddr
                nsects = struct.unpack_from("<I", self.d, off + 64)[0]
                soff = off + 72
                for _ in range(nsects):
                    sname = self.d[soff:soff + 16].rstrip(b"\x00").decode()
                    addr, size = struct.unpack_from("<QQ", self.d, soff + 32)
                    foff = struct.unpack_from("<I", self.d, soff + 48)[0]
                    self.sections[sname] = (addr, size, foff)
                    soff += 80
            off += cmdsize

    def read(self, addr, n):
        for vmaddr, vmsize, fileoff, filesize in self.segments:
            if vmaddr <= addr < vmaddr + filesize:
                o = fileoff + (addr - vmaddr)
                return self.d[o:o + n]
        return b""

    def u64(self, addr):
        b = self.read(addr, 8)
        return struct.unpack("<Q", b)[0] if len(b) == 8 else 0

    def ptr(self, addr):
        """Read a chained-fixup-encoded pointer (DYLD_CHAINED_PTR_64_OFFSET).

        bit 63 set -> bind, not a file-backed pointer -> 0.
        bits 50..0 -> offset from the mach header vmaddr.
        """
        v = self.u64(addr)
        if v == 0:
            return 0
        if v >> 63:
            return 0
        return self.image_base + (v & 0x7FFFFFFFFFFF)

    def u32(self, addr):
        b = self.read(addr, 4)
        return struct.unpack("<I", b)[0] if len(b) == 4 else 0

    def cstr(self, addr):
        out = bytearray()
        while True:
            b = self.read(addr + len(out), 1)
            if not b or b == b"\x00" or len(out) > 300:
                break
            out += b
        return out.decode("utf-8", "ignore")


def main():
    mo = MachO(sys.argv[1])
    needles = [n.lower() for n in sys.argv[2:]]

    cl_addr, cl_size, cl_off = mo.sections["__objc_classlist"]
    count = cl_size // 8

    rows = []
    for i in range(count):
        cls = mo.ptr(cl_addr + i * 8)
        if not cls:
            continue
        data = mo.ptr(cls + 32) & ~0x7
        if not data:
            continue
        name_ptr = mo.ptr(data + 24)
        cname = mo.cstr(name_ptr)
        methlist = mo.ptr(data + 32)
        if not methlist:
            continue
        entsize_flags = mo.u32(methlist)
        relative = bool(entsize_flags & 0x80000000)
        entsize = entsize_flags & 0xFFFC
        n = mo.u32(methlist + 4)
        if entsize < 12 or n > 5000:
            continue
        for j in range(n):
            ent = methlist + 8 + j * entsize
            if relative:
                raw = mo.read(ent, 4)
                if len(raw) != 4:
                    continue
                rel = struct.unpack("<i", raw)[0]
                sel = (ent + rel) if rel else 0
            else:
                sel = mo.ptr(ent)
            if not sel:
                continue
            sname = mo.cstr(sel)
            if needles and not any(x in sname.lower() for x in needles):
                continue
            rows.append((sname, cname))

    rows.sort()
    for sel, cname in rows:
        print(f"{sel:45s} {cname}")
    print(f"\n{len(rows)} matches across {len(set(r[1] for r in rows))} classes")


if __name__ == "__main__":
    main()
