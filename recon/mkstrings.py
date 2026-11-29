#!/usr/bin/env python3
"""Extract printable ASCII + UTF-16LE runs from a Mach-O, like `strings -a`."""
import re
import sys

def runs(data, minlen=5):
    # ASCII
    for m in re.finditer(rb"[\x20-\x7e]{%d,}" % minlen, data):
        yield m.group().decode("ascii", "ignore")
    # UTF-16LE
    for m in re.finditer(rb"(?:[\x20-\x7e]\x00){%d,}" % minlen, data):
        yield m.group().decode("utf-16le", "ignore")

def main():
    path = sys.argv[1]
    out = sys.argv[2] if len(sys.argv) > 2 else None
    with open(path, "rb") as f:
        data = f.read()
    seen = set()
    lines = []
    for s in runs(data):
        if s not in seen:
            seen.add(s)
            lines.append(s)
    text = "\n".join(lines)
    if out:
        with open(out, "w", encoding="utf-8", errors="ignore") as f:
            f.write(text)
        print(f"{len(lines)} strings -> {out}")
    else:
        print(text)

if __name__ == "__main__":
    main()
