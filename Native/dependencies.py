"""Fetch the two pinned C source dependencies for development builds."""
from pathlib import Path
import subprocess
import sys

root = Path(sys.argv[1])
root.mkdir(parents=True, exist_ok=True)
for name, repo, tag, commit in [
    ("civetweb", "civetweb/civetweb", "v1.16", "d7ba35bbb649209c66e582d5a0244ba988a15159"),
    ("qrcodegen", "nayuki/QR-Code-generator", "v1.8.0", "720f62bddb7226106071d4728c292cb1df519ceb"),
]:
    dest = root / name
    if not dest.exists():
        subprocess.run(["git", "clone", "--depth=1", "--branch", tag,
                        f"https://github.com/{repo}.git", str(dest)], check=True)
    actual = subprocess.check_output(["git", "-C", str(dest), "rev-parse", "HEAD"], text=True).strip()
    if actual != commit:
        sys.exit(f"Unexpected revision in {dest}: {actual}")
