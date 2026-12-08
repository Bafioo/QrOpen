"""Embed UI resources in the executable so runtime lookup never depends on cwd."""
import json
from pathlib import Path
import sys

with Path(sys.argv[1]).open("w", encoding="ascii") as output:
    for name in ("mobile.html", "mobile.js", "mobile.css", "desktop.tcl"):
        print("static const char", name.replace(".", "_") + "[] =", file=output)
        for line in Path(name).read_text(encoding="utf-8").splitlines(keepends=True):
            # Emit the source as UTF-8 bytes independent of the compiler code page.
            literal = "".join(f"\\{b:03o}" if b >= 128 else json.dumps(chr(b))[1:-1]
                              for b in line.encode())
            print(f'"{literal}"', file=output)
        print(";", file=output)
