# QrOpen interface

The native app keeps the desktop and phone interface from `main`.

## Desktop

QrOpen starts a loopback listener and a temporary Cloudflare tunnel. Once the
tunnel is ready, the desktop window shows the QR code, clickable link, current
shared folder, **Change folder**, and **Close**. It starts with the Desktop
folder, or the home folder if Desktop does not exist. Changing the folder
keeps the existing link and applies to subsequent requests.

## Phone

The same browser page offers both **Send to computer** and **Download from
computer**. Uploaded files go into the selected folder; its existing files
can be downloaded through the same link. The phone needs no app.

Anyone with the complete link can read eligible files in the selected folder
and submit uploads while the app is running. Use a dedicated folder for files
you intend to share, and close the app to end the session.
