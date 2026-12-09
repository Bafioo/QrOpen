<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="images/file-folder-white.png">
    <source media="(prefers-color-scheme: light)" srcset="images/file-folder.png">
    <img src="images/file-folder.png" alt="QR-OPEN logo" width="88">
  </picture>
</p>

<h1 align="center">QR-OPEN</h1>

<p align="center">Two-way file transfer between computers and phones. No phone app or account required.</p>

This branch runs the same shared-folder workflow and uses the same desktop and
phone interface as `main`, with a native C transfer engine and Tcl/Tk desktop.
The stable release is still the separate Python edition.

## Install on Windows x64

1. Open a successful [Native preview run on this branch](https://github.com/Bafioo/QrOpen/actions?query=branch%3Afeature%2Fnative-installer).
2. Download the **QrOpen-Windows-Installer** artifact, then extract `QrOpen-Setup-x64.exe`.
3. Run setup, then launch **QrOpen** from the Start menu or the final setup screen.

Setup is per-user. It includes the Tcl/Tk runtime and the Cloudflare helper
and requires no Python or MSYS2 at runtime. The preview installer and app are
unsigned.

## Share files both ways

1. Open **QrOpen** and wait for the QR code. The app starts a temporary HTTPS
   link and initially shares Desktop, or the home folder if Desktop is absent.
2. Use **Change folder** to share a dedicated folder instead. This changes where
   uploads are saved and what can be downloaded, without changing the link.
3. Scan the QR code with your phone. The same browser page lets you **Send to
   computer** and **Download from computer**. Uploads are limited to 100 MB each.
4. Choose **Close** to end the session and revoke the link.

Anyone with the full link can transfer files while it is active. Only share the
link with people you trust. Quick Tunnels depend on Cloudflare. The app closes
the connection when you close the window. Linux and standalone source builds
can use a separately installed `cloudflared` on PATH.

### If the QR code does not appear

The window opens before Cloudflare connects. If the tunnel cannot be created,
QrOpen keeps the window open and shows **Retry connection**. A failed QUIC
connection can be retried over HTTP/2 without changing your shared folder.
If the error persists, keep the exact message shown in the window. Cloudflare
needs outbound connectivity; QrOpen does not change firewall settings.

## Build from source

On Debian or Ubuntu:

```sh
sudo apt install build-essential git python3 pkg-config tcl8.6-dev tk8.6
cd Native
make deps
make -j
./build/QrOpen
```

On Windows use the **MSYS2 UCRT64** shell:

```sh
pacman -S --needed make git mingw-w64-ucrt-x86_64-{gcc,pkgconf,python,tcl,tk,zlib}
cd Native
make deps
make -j
./build/QrOpen.exe
strip build/QrOpen.exe
python windows_zip.py build/QrOpen.exe /ucrt64 build/QrOpen-native-win64.zip
```

To build the installer after creating the portable ZIP, install Inno Setup 6 and run
`pwsh -File Native/installer/build.ps1` from the repository root. The setup executable
is written to `Native/build/installer/`. The build verifies the pinned Windows
`cloudflared` download before bundling it.

The build pins CivetWeb and the QR encoder to specific Git commits. The mobile UI and desktop layout are embedded in the binary. Tcl/Tk is dynamically linked. Linux drag-and-drop also works when the optional tkdnd package is installed.

## Verify

From `Native/`, `make test` exercises the compiled server on loopback. With a graphical display, run `build/driver tests/gui.tcl` to check the original desktop layout, QR display and folder controls. On a headless Linux machine use `xvfb-run -a build/driver tests/gui.tcl`.

For a reproducible download comparison, install Python with Tkinter and run:

```sh
python3 tests/benchmark.py build/driver --mib 64 --runs 7
```

This times complete HTTP downloads of the same cached file on loopback. It excludes GUI startup, QR scanning, disks on other hosts, Wi-Fi and Cloudflare. The client runs in a separate process from each server.

The original Python implementation and PyInstaller spec are retained under `Python/` and `FileExe/` for comparison.
