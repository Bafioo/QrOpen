# QrOpen · native preview

Send selected files from a computer to a phone, or receive files into a folder.
The phone uses its browser. The desktop app uses C, CivetWeb and Tcl/Tk 8.6.
Python is used by the build and test tools only.

## Try it

On Windows, extract the complete native preview ZIP and open **QrOpen/bin/QrOpen.exe**.
Keep the adjacent DLLs and the lib directory together. The preview is unsigned.
The existing GitHub release is the Python edition.

1. Choose **Internet** for separate networks or **Trusted Wi-Fi** for a direct connection.
2. Choose **Send files…** and select individual files, or **Receive files…** and choose a destination. Windows also accepts files dropped from Explorer.
3. Scan the QR or use **Copy link**. In receive mode, selecting files on the phone starts a queue with progress, cancel and retry per file.
4. Choose **End session** to revoke the link. Start another session to change files or direction.

Internet mode starts a temporary Cloudflare tunnel to a loopback listener. Install
cloudflared on the computer first (Windows: `winget install --id Cloudflare.cloudflared`).
Quick Tunnels depend on the Cloudflare service. The app closes the session if the
tunnel process exits. Cloudflare is an intermediary for the data.

Trusted Wi-Fi uses **unencrypted HTTP** on one selected private IPv4 interface.
Use it only on a trusted network. The PC and phone need to reach each other, and the
computer's firewall must allow the connection on that network. This mode works offline.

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

The build pins CivetWeb and the QR encoder to specific Git commits. The mobile UI and desktop layout are embedded in the binary. Tcl/Tk is dynamically linked. Linux drag-and-drop also works when the optional tkdnd package is installed.

## Verify

From `Native/`, `make test` exercises the compiled server on loopback. With a graphical display, run `build/driver tests/gui.tcl` to check the desktop controls, QR generation, clipboard, revocation and tunnel startup failure. On a headless Linux machine use `xvfb-run -a build/driver tests/gui.tcl`.

For a reproducible download comparison, install Python with Tkinter and run:

```sh
python3 tests/benchmark.py build/driver --mib 64 --runs 7
```

This times complete HTTP downloads of the same cached file on loopback. It excludes GUI startup, QR scanning, disks on other hosts, Wi-Fi and Cloudflare. The client runs in a separate process from each server.

The original Python implementation and PyInstaller spec are retained under `Python/` and `FileExe/` for comparison. That edition shares a folder using a different session model. The instructions above apply to the native preview.
