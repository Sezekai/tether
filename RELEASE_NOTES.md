# Tether 1.0.4

- **Update check** on the phone and the PC. When Tether starts (and twice a day while it runs) it asks GitHub for the newest release. If there's a newer one, a card at the top of Home says so (and the PC window's title bar shows an "Update" pill). **Update** opens the download page in your browser so you can install it yourself; **Later** hides the card until the next version.
- **Settings → About → Version** shows the version you have, whether it's up to date, and a **Check now** button.
- Nothing is ever downloaded or installed by itself.

---

# Tether 1.0.3

**PC window**
- Maximised, the window no longer hangs off the screen at the edges.
- The side bar is wider, with each screen's name beside its icon (and its key).
- Pages use more of the width (centred, with margins), and app tiles are wider, so app names aren't cut off. Long names wrap onto a second line.
- The mouse wheel scrolls a page wherever the pointer is, not just over the middle.
- Files and folders highlight when the mouse is over them.
- The window opens bigger by default.

**Both**
- The mouse's back button (and Esc) works everywhere, including over the file viewer, sheets and dialogs.

---

# Tether 1.0.2

**Phone**
- "Sleep again when done" now switches off and its times can be changed (the card wasn't redrawing after a change).
- The bottom bar is now a regular bar along the bottom edge, with no gap.
- Files open full screen. Swipe left and right for the other files in the folder, and swipe down anywhere to close.
- Pictures and videos have a black full-screen view with nothing else on screen (tap the picture, or the full-screen button). Swipe between files there too; pinch or double-tap to zoom pictures.
- The file actions are now same-size tiles, four to a row, and Copy path matches the rest.
- Apps: open apps are listed first ("Open now"), on Home too.
- Layout fixes everywhere: choices wrap onto the next line instead of being cut off, wide buttons move under their label on narrow screens, long titles shrink to fit, and Files' buttons sit on their own line under the folder trail. Very large system text is capped a little (Tether has its own Text size in Look).

**PC window**
- More space above each page's heading.

---

# Tether 1.0.1

- The System screen shows real numbers straight away, instead of zeros for its first second.

If you already have 1.0.0: quit Tether from the tray, replace the `App` folder, and start `App\Tether.exe` again. Install the new APK over the old one.

---

# Tether 1.0.0

The first version: the PC helper, the Tether window and the phone app.

## Getting started
1. Unzip `Tether-v1.0.0-windows.zip` into `E:\Pictures` and run `Tether\App\Tether.exe`. Allow it through the firewall on private networks if Windows asks.
2. Install `Tether-v1.0.0-android.apk` on the phone, tap **Find my PC**, and type the code from **Make a pairing code** on the PC.

## What's in it
- **Wake** the PC from sleep, with a progress bar until it answers, and **Sleep again when done** (back to sleep after 10 min unused, adjustable).
- **Apps:** open and close with live progress (Starting → Opening → Ready), keep the PC awake while an app is open or in use, auto-close when idle. Your apps beside Tether and Claude are found on first run.
- **System:** CPU, memory, GPU, disk, network and battery graphs, drives, and every running program with End.
- **Files:** browse, search, previews, copy to the phone (Downloads/Tether), send from the phone, open on the PC, rename, move with undo, Recycle Bin.
- **Clipboard:** text and pictures both ways, with recent history.
- **Share to Tether** from any Android app.
- **Power:** lock, screen off, sleep, restart, shut down.
- A new playful look, "Night candy", with its own Appearance screen and theme files that work with your other apps.
