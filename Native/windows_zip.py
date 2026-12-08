"""Bundle the MinGW-w64 Tcl/Tk runtime alongside the application."""
from pathlib import Path
import argparse
import zipfile

parser = argparse.ArgumentParser()
parser.add_argument("executable", type=Path)
parser.add_argument("prefix", type=Path, help="MSYS2 UCRT64 prefix")
parser.add_argument("output", type=Path)
args = parser.parse_args()
here = Path(__file__).resolve().parent
with zipfile.ZipFile(args.output, "w", zipfile.ZIP_DEFLATED) as archive:
    archive.write(args.executable, "QrOpen/bin/QrOpen.exe")
    for dll in ("tcl86.dll", "tk86.dll", "zlib1.dll"):
        archive.write(args.prefix / "bin" / dll, "QrOpen/bin/" + dll)
    for package in ("tcl8.6", "tk8.6"):
        root = args.prefix / "lib" / package
        if not (root / ("init.tcl" if package == "tcl8.6" else "tk.tcl")).exists():
            raise SystemExit(f"Runtime missing: {root}")
        for path in sorted(root.rglob("*")):
            if path.is_file() and "demos" not in path.relative_to(root).parts:
                archive.write(path, "QrOpen/" + path.relative_to(args.prefix).as_posix())
    for path in sorted((here / "notices").glob("*.txt")):
        archive.write(path, "QrOpen/notices/" + path.name)
    archive.writestr("QrOpen/START-HERE.txt",
        "Extract the complete folder, then open bin/QrOpen.exe.\n"
        "Select Send files or Receive files. Scan the QR code on your phone.\n"
        "Trusted Wi-Fi uses local HTTP. Internet mode requires cloudflared on PATH.\n")
