# QrOpen interface

The desktop belongs to the person choosing what to share. The mobile page belongs
to the person performing that one action. Opening the desktop app starts neither
a listener nor a tunnel.

## Desktop states

| State | Visible controls | Feedback |
| --- | --- | --- |
| Ready | Internet or Trusted Wi-Fi, Send to phone, Receive from phone | Prompt to choose what to share. LAN shows its interface and HTTP notice. |
| Connecting | End session | Keep the event loop responsive while cloudflared starts. |
| Sharing | QR, Copy link, End session | Show the selection count and last completed transfer. |
| Receiving | QR, Copy link, End session, Open receiving folder | Show the actual destination and the final filename, including a duplicate suffix. |
| Ended or disconnected | Network and file selection | Remove the QR and explain why the session ended. |

Keep the original monochrome palette, monospace presentation and folder mark.
Use native selection dialogs; show each connection choice next to its consequences.
Label actions by transfer direction rather than by implementation detail. Keep the four-module quiet zone around the QR
and scale its pixels by an integer factor. Short status messages belong near the action.

## Phone

Send mode lists downloadable filenames. Receive mode immediately queues selected
files and gives each row its own byte progress, cancel, retry and completion state.
Use visible text as well as a progress bar. Completed rows stay on screen. Render
filenames as text. Keep all assets local to the session.
