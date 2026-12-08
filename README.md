<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="images/file-folder-white.png">
    <source media="(prefers-color-scheme: light)" srcset="images/file-folder.png">
    <img src="images/file-folder.png" alt="QrOpen logo" width="88">
  </picture>
</p>

<h1 align="center">QrOpen</h1>

<p align="center">Two-way file transfer between computers and phones. No phone app or account required.</p>

This branch is the native C desktop preview. It keeps the existing send and receive
flow, with a redesigned desktop interface and a Windows x64 installer. The stable
GitHub release is still the separate Python edition.

## Install on Windows x64

1. Open a successful [Native preview run on this branch](https://github.com/Bafioo/QrOpen/actions?query=branch%3Afeature%2Fnative-installer).
2. Download the **QrOpen-Windows-Installer** artifact, then extract `QrOpen-Setup-x64.exe`.
3. Run setup, then open **QrOpen** from the Start menu or from the final setup screen.

Setup is per-user. It includes the Tcl/Tk runtime and the Cloudflare helper
needed for Internet mode. You do not need to install Python or MSYS2 or edit
your PATH. The preview installer and app are unsigned.

## Send or receive files

1. Choose **Internet** to connect across networks or **Trusted Wi-Fi** for a direct connection.
2. Choose **Send to phone…** and select individual files, or **Receive from phone…** and choose a destination. Windows also accepts files dropped from Explorer.
3. Scan the QR code or choose **Copy link**. In receive mode, selecting files on the phone starts a queue with progress, cancel and retry per file.
4. Choose **End session** to revoke the link. Start another session to change files or direction.

Internet mode starts a temporary Cloudflare tunnel to a loopback listener. Quick
Tunnels depend on Cloudflare, which handles the connection between devices. The
app ends the sharing session if the tunnel process exits. Linux and standalone
source builds can also use a separately installed `cloudflared` on PATH.

Trusted Wi-Fi uses **unencrypted HTTP** on one selected private IPv4 interface.
Use it only on a trusted network. The PC and phone need to reach each other, and
the computer's firewall must allow the connection on that network. This mode works
without Internet access.

## Phone-to-computer demo

![A file selected on the phone is acknowledged after the PC saves it](images/native-phone-to-pc.gif)

Captured from a mobile-sized Chromium window against the native server on loopback.

## Sharing rules

- Nothing is shared at launch. Each session has a fresh 192-bit random URL secret. Anyone who possesses the complete link can perform the selected action while it is active.
- Send mode serves only the selected regular files through numeric IDs. It holds them open for the session and accepts no uploads. Avoid editing a file during transfer.
- Receive mode has no download or directory-list route. The server validates names, writes to exclusive temporary files and publishes completed files without replacing existing ones. Duplicates receive a numbered suffix.
- Each upload is limited to 100 MB. Completed and in-flight uploads share a session allowance of 1 GB and 1024 files. Four HTTP workers stream data in bounded buffers.
- On Linux, receiving requires a destination filesystem that supports hard links. An interrupted request removes its own temporary file. An abrupt process or power failure may leave a hidden partial file.
- A lost network response can arrive after a file was saved. Check the PC before retrying an ambiguous transfer.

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

From `Native/`, `make test` exercises the compiled server on loopback. With a graphical display, run `build/driver tests/gui.tcl` to check the desktop controls, QR generation, clipboard, revocation and tunnel startup failure. On a headless Linux machine use `xvfb-run -a build/driver tests/gui.tcl`.

For a reproducible download comparison, install Python with Tkinter and run:

```sh
python3 tests/benchmark.py build/driver --mib 64 --runs 7
```

This times complete HTTP downloads of the same cached file on loopback. It excludes GUI startup, QR scanning, disks on other hosts, Wi-Fi and Cloudflare. The client runs in a separate process from each server.

The original Python implementation and PyInstaller spec are retained under `Python/` and `FileExe/` for comparison. That edition shares a folder using a different session model. The instructions above apply to the native preview.
