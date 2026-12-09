<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="images/file-folder-white.png">
    <source media="(prefers-color-scheme: light)" srcset="images/file-folder.png">
    <img src="images/file-folder.png" alt="QR-OPEN logo" width="88">
  </picture>
</p>

<h1 align="center">QR-OPEN</h1>

<p align="center">
  Two-way file transfer between computers and smartphones.<br>
  No phone app or account. Just a temporary HTTPS tunnel and a QR code.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Native-C%20%2B%20Tcl%2FTk-201d1d?style=flat-square" alt="Native C and Tcl/Tk">
  <img src="https://img.shields.io/badge/OS-Windows%20%7C%20Linux-201d1d?style=flat-square" alt="Windows and Linux">
  <img src="https://img.shields.io/badge/transfer-Internet-201d1d?style=flat-square" alt="Internet transfer">
</p>

---

QrOpen starts a local HTTP server, exposes it through a temporary Cloudflare HTTPS URL, and displays a QR code. The computer and smartphone can use different networks.

```text
smartphone --HTTPS--> Cloudflare edge --Tunnel--> QrOpen on 127.0.0.1
```

## PC-to-phone demo

![QrOpen demo: a sample text file is downloaded in an iPhone-sized browser](images/pc-to-phone-demo.gif)

Captured from QrOpen using a sample file and an iPhone-sized browser in a local test. No public tunnel was used for this recording.

## `[+]` Features

- `[+]` Transfer files from **computer to smartphone** through a browser.
- `[+]` Transfer one or more files from **smartphone to computer**.
- `[+]` Temporary public HTTPS address and QR code ready at every launch.
- `[+]` Choose the shared folder from the desktop interface.
- `[+]` Stream uploads and downloads without loading entire files into memory.
- `[+]` Rename duplicates automatically: `photo (1).jpg`, `photo (2).jpg`.
- `[+]` Minimal desktop interface for Windows and Linux.
- `[+]` No account, database, domain, port forwarding, or router setup.

## `[>]` Usage

1. Connect the computer to the Internet.
2. Start QrOpen and wait for the Quick Tunnel URL.
3. Select the folder to share if needed.
4. Scan the QR code with the smartphone.
5. Download listed files or select files to send to the computer.
6. Close QrOpen to stop the server.

> In the native preview, the desktop window opens while Cloudflare connects. If the QR code does not appear because the tunnel failed, select **Retry connection**.

## `[$]` Installation

### Windows x64 — installer

Download and run `QrOpen-Setup-x64.exe` from [Releases](https://github.com/Bafioo/QrOpen/releases) once the native version is published. Setup installs QrOpen for your Windows user and bundles Tcl/Tk and `cloudflared`. No Python or separate Cloudflare installation is required.

For this branch before release, download **QrOpen-Windows-Installer** from a successful [Windows build](https://github.com/Bafioo/QrOpen/actions/workflows/native-preview.yml?query=branch%3Afeature%2Fnative-installer) and extract the same setup executable. [v1.1.0](https://github.com/Bafioo/QrOpen/releases/tag/v1.1.0) is the existing Python release and still requires a separate `cloudflared` installation.

> The installer is not digitally signed. Windows SmartScreen may display a warning on first launch.

### Windows — Python reference from source

Requires Python 3.10 or newer.

```powershell
py -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r .\Python\requirements.txt
.\.venv\Scripts\python.exe .\Python\qropen.py
```

### Linux — Python reference from source

Install Python, `venv`, Tk, and [`cloudflared`](https://developers.cloudflare.com/tunnel/downloads/). On Debian or Ubuntu:

```bash
sudo apt install python3 python3-venv python3-tk
python3 -m venv .venv
./.venv/bin/python -m pip install -r Python/requirements.txt
./.venv/bin/python Python/qropen.py
```

## `[x]` Security

- The public link contains a new high-entropy random token for every launch.
- The origin server listens only on `127.0.0.1`; Cloudflare Tunnel is its only public route.
- Received filenames are sanitized to prevent access outside the shared folder.
- Symbolic links and incomplete `.part` files are excluded from listings.
- Existing files are never overwritten.
- Each uploaded file is limited to **100 MB**, matching Cloudflare's Free-plan request limit.
- The server stops when the application closes.

Traffic between the browser and Cloudflare uses HTTPS, and `cloudflared` creates the outbound tunnel to the local server. No inbound router port is opened. Cloudflare remains an intermediary for transferred data.

Anyone with the QR code or full link can read and upload files while the server is running. Share it only with trusted people, select a folder without sensitive data, and close QrOpen immediately after the transfer.

Cloudflare Quick Tunnels are intended for testing and development, provide no uptime SLA, and allow up to 200 concurrent in-flight requests. The public URL changes at every launch. Downloads have no fixed response-body limit, but connection speed and timeout constraints still apply. Use a named Cloudflare Tunnel for production.

Quick Tunnels may not start when `~/.cloudflared/config.yaml` exists. Move that configuration out of the directory temporarily or use a named tunnel instead.

## `[?]` Testing

Run tests from the project root:

```bash
python -m unittest discover -s Python -p "test_*.py" -v
```

To test the native transfer engine, run `make -C Native test` after installing the native build dependencies below.

## `[#]` Build

On Debian or Ubuntu, install [`cloudflared`](https://developers.cloudflare.com/tunnel/downloads/) separately and build the C/Tcl/Tk app:

```bash
sudo apt install build-essential git python3 pkg-config tcl8.6-dev tk8.6
make -C Native deps
make -C Native -j
./Native/build/QrOpen
```

For Windows x64, the [native build workflow](.github/workflows/native-preview.yml) runs the installer smoke test before saving the setup executable. For a release, attach the tested `QrOpen-Setup-x64.exe` directly as the Windows asset, without the Actions ZIP or a separate portable executable.

## `[/]` Structure

```text
QrOpen/
├── Python/                # reference implementation for comparisons
│   ├── qropen.py          # original application and local server
│   ├── test_qropen.py     # transfer and filename safety tests
│   └── requirements.txt
├── images/                # Windows and GUI icons
├── Native/                # C transfer engine, Tcl/Tk UI, and Windows installer
├── README.md
└── .gitignore
```

## `[+]` Contributing

Issues and pull requests are welcome. Keep changes small, run the tests, and do not include `build/`, `dist/`, virtual environments, or personal files.

---

<p align="center"><code>[x] local · temporary · two-way</code></p>
