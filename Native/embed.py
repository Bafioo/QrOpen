"""Embed UI resources in the executable so runtime lookup never depends on cwd."""
import base64
import hashlib
import json
import re
from pathlib import Path
import sys
from brand import browser_brand

shared = Path("shared.html").read_text(encoding="utf-8").replace("{{PIXEL_BRAND}}", browser_brand())
with Path(sys.argv[1]).open("w", encoding="ascii") as output:
    for name in ("shared.html", "mobile.html", "mobile.js", "mobile.css", "desktop.tcl"):
        print("static const char", name.replace(".", "_") + "[] =", file=output)
        for line in (shared if name == "shared.html" else Path(name).read_text(encoding="utf-8")).splitlines(keepends=True):
            # Emit the source as UTF-8 bytes independent of the compiler code page.
            literal = "".join(f"\\{b:03o}" if b >= 128 else json.dumps(chr(b))[1:-1]
                              for b in line.encode())
            print(f'"{literal}"', file=output)
        print(";", file=output)
    # Hash the exact inline resources emitted in the shared-folder page.
    for tag in ("script", "style"):
        text = re.search(fr"<{tag}>(.*?)</{tag}>", shared, re.S).group(1).encode()
        digest = base64.b64encode(hashlib.sha256(text).digest()).decode()
        print(f'static const char shared_{tag}_sha256[] = "{digest}";', file=output)
    logo_b64 = base64.b64encode(Path("../images/qropen-pixel-app.png").read_bytes()).decode("ascii")
    print("static const char logo_b64[] =", file=output)
    for offset in range(0, len(logo_b64), 100):
        print(f'"{logo_b64[offset:offset + 100]}"', file=output)
    print(";", file=output)
