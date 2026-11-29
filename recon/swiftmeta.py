#!/usr/bin/env python3
"""
swiftmeta.py — pull Swift nominal type + field names out of a Mach-O.

Walks __swift5_types -> context descriptors -> __swift5_fieldmd -> __swift5_reflstr
and prints `Type: field1, field2, ...` for every type, plus protocol requirement
names from __swift5_proto.

usage: python swiftmeta.py <macho> > out.txt
"""
import struct
import sys

MH_MAGIC_64 = 0xFEEDFACF
LC_SEGMENT_64 = 0x19


def load_sections(path):
    data = open(path, "rb").read()
    magic = struct.unpack_from("<I", data, 0)[0]
    if magic != MH_MAGIC_64:
        raise SystemExit(f"not a thin 64-bit Mach-O (magic {magic:#x})")

    ncmds = struct.unpack_from("<I", data, 16)[0]
    off = 32
    sections = {}
    seg_vm = []  # (vmaddr, fileoff, filesize)

    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == LC_SEGMENT_64:
            segname = data[off + 8:off + 24].rstrip(b"\x00").decode()
            vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<QQQQ", data, off + 24)
            nsects = struct.unpack_from("<I", data, off + 64)[0]
            seg_vm.append((vmaddr, fileoff, filesize))
            soff = off + 72
            for _ in range(nsects):
                sectname = data[soff:soff + 16].rstrip(b"\x00").decode()
                addr, size = struct.unpack_from("<QQ", data, soff + 32)
                foff = struct.unpack_from("<I", data, soff + 48)[0]
                sections[(segname, sectname)] = (addr, size, foff)
                soff += 80
        off += cmdsize
    return data, sections


def cstr(data, off):
    if off <= 0 or off >= len(data):
        return ""
    end = data.find(b"\x00", off)
    if end < 0:
        return ""
    return data[off:end].decode("utf-8", "ignore")


def read_rel_cstr(data, at):
    """int32 relative offset at `at` -> string."""
    rel = struct.unpack_from("<i", data, at)[0]
    if rel == 0:
        return ""
    return cstr(data, at + rel)


def main():
    path = sys.argv[1]
    data, sections = load_sections(path)

    def sect(name):
        for (seg, s), v in sections.items():
            if s == name:
                return v
        return (0, 0, 0)

    t_addr, t_size, t_off = sect("__swift5_types")
    p_addr, p_size, p_off = sect("__swift5_proto")
    if not t_size:
        raise SystemExit("no __swift5_types")
    print(f"# types section: {t_size} bytes @ {t_off:#x}", file=sys.stderr)

    out = []
    n = t_size // 4
    for i in range(n):
        ent = t_off + i * 4
        rel = struct.unpack_from("<i", data, ent)[0]
        desc = ent + rel
        if desc + 20 > len(data):
            continue
        flags = struct.unpack_from("<I", data, desc)[0]
        kind = flags & 0x1F
        name = read_rel_cstr(data, desc + 8)
        fdesc_rel = struct.unpack_from("<i", data, desc + 16)[0]
        if fdesc_rel == 0 or not name:
            continue
        fdesc = desc + 16 + fdesc_rel
        if fdesc + 8 > len(data):
            continue
        num_fields = struct.unpack_from("<I", data, fdesc + 4)[0]
        if num_fields == 0 or num_fields > 400:
            continue

        fields = []
        rec = fdesc + 8
        kind_word = struct.unpack_from("<I", data, fdesc)[0]

        class_kinds = {1}  # Class
        for _ in range(min(num_fields, 400)):
            var_rel = struct.unpack_from("<i", data, rec)[0]
            fname = ""
            if var_rel:
                fname = cstr(data, rec + var_rel)
            n_mangled = struct.unpack_from("<I", data, rec + 8)[0]
            rec += 12 + 4 * n_mangled
            if fname:
                fields.append(fname)

        # For classes the field descriptor also carries superclass + offsets,
        # handled by the numMangledTypeNames count above.
        out.append((name, fields))

    sys.stdout.reconfigure(encoding="utf-8", errors="ignore")
    for name, fields in out:
        print(f"{name}: {', '.join(fields)}")

    # protocols
    if p_size:
        print("\n# --- protocol requirements ---")
        for i in range(p_size // 4):
            ent = p_off + i * 4
            rel = struct.unpack_from("<i", data, ent)[0]
            desc = ent + rel
            flags = struct.unpack_from("<I", data, desc)[0]
            pname = read_rel_cstr(data, desc + 8)
            if not pname:
                continue
            num_reqs = struct.unpack_from("<I", data, desc + 12)[0]
            if num_reqs == 0 or num_reqs > 200:
                continue
            reqs = []
            rec = desc + 16
            for _ in range(num_reqs):
                kind2 = struct.unpack_from("<I", data, rec)[0]
                kk = kind2 & 0x0F
                if kk in (0, 1, 2):
                    nm = read_rel_cstr(data, rec + 4)
                    rec += 8
                    if kk != 2 and nm:
                        reqs.append(nm)
                else:
                    break
            if reqs:
                print(f"{pname}: {', '.join(reqs)}")


if __name__ == "__main__":
    main()
