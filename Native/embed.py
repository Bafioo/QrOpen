"""Embed UI resources in the executable so runtime lookup never depends on cwd."""
import base64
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
    # Share the README's original logo without shipping a runtime asset path.
    logo_b64 = base64.b64encode(Path("../images/file-folder.png").read_bytes()).decode("ascii")
    print("static const char logo_b64[] =", file=output)
    for offset in range(0, len(logo_b64), 100):
        print(f'"{logo_b64[offset:offset + 100]}"', file=output)
    print(";", file=output)
