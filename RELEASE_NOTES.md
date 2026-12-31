# Tether 1.2.3

- **Tether on the PC updating itself:** if its install can't start, Tether shows why, keeps running, and keeps the update it downloaded. Pressing **Update** again installs it straight away without downloading it a second time, as the updates kit asks of every app. The kept update is only used for that version and only if its files are all there. Otherwise Tether downloads it again.

---

# Tether 1.2.2

Updates kit 1.3 (app-standards):
- **Phone:** if Android's installer can't be opened, the error shows and the update stays downloaded. **Install** tries again without downloading it a second time.

---

# Tether 1.2.1

Updates kit 1.2 (app-standards):
- **Phone:** the updater is the kit 1.2 copy. A new Tether version is only offered once its phone file is actually there, so Update can't fail on a release that isn't finished. The tidy-up no longer removes an update that's downloading or waiting to be installed.
- **PC, when Tether restarts to update itself:** it now starts the install first. Only once that has started does it stop other apps' downloads properly ("Stopped. Nothing was changed."). If another app is being closed or put in place at that moment, Tether waits for it to finish first, rather than cutting it off. If the install can't start, you see the error, and Tether and everything it's doing keep running.

---

# Tether 1.2.0

**Found on this PC**
- Tether looks for your apps by itself: when Tether starts, every 30 minutes, and when you press **Look for my apps** (in Add an app) or the refresh button on the card.
- New apps that aren't in your list yet (like Orbit) appear in a **Found on this PC** card on Apps and Home, on the phone and the PC. **Add** adds one; **Not now** stops suggesting it.
- If an app in your list has moved to another folder, the card says so and **Use new place** points it there, keeping its settings.
- Where it looks: the folder Tether is in (beside your other apps), the folders your listed apps are in, and, in the PC window, any folders you add under **Where to look…**. It finds apps by their `app-info.json` (every app built to the updates kit has one), or by the usual `<App>\App\<App>.exe` layout, and it finds Claude.
- Nothing is added or changed until you choose.

**Claude, and other apps that change folder when they update**
- Claude from the Microsoft Store lives in a folder named after its version, so every Claude update moved it and Tether said "The program isn't at its saved place any more". Tether now follows it to the new folder by itself, and recognises it as open whichever version is running.
- Microsoft Store apps (Claude included) are now in the **Add an app** Start menu list, on the phone too. Tether opens them the way the Start menu does, which keeps working after updates.
- Apps whose installer keeps each version in its own folder (`app-1.2.3`) are followed to the newest one the same way.

---

# Tether 1.1.2

- **PC window at startup:** Tether no longer opens at full screen size without being maximised, with its edges cut off. If the window wouldn't fit your screen, it now opens maximised, and restoring it gives a normal-sized window in the middle of the screen. If it fits but hangs off an edge, it's moved back onto the screen.
- Maximising no longer overwrites the window's normal size, which is what caused it.

---

# Tether 1.1.1

- **PC window, maximised:** the minimise, maximise and close buttons sit right in the top-right corner again, and there's no gap around the edges. Tether now measures whether any of the window is really off the screen (usually none is) instead of padding by a fixed amount.

---

# Tether 1.1.0

**Update your PC apps from your phone**
- Tether checks GitHub for new versions of the apps in your list (Docket today; your other apps as they add support) and of Tether itself. Home shows an **Updates** card; each app's tile shows "Update: …", and its sheet has a Version and updates section.
- **Update** downloads the new version on the PC with a progress bar, percentage, speed, time elapsed and time left (Stop cancels it), and checks it's complete and undamaged.
- If the app is open, Tether closes it properly first (even when it's in the tray), puts the new version in place of the old `App` folder, and opens it again. Its settings and files aren't touched. If anything goes wrong, the old version is put back and the card says why.
- If an app won't close, nothing is changed and you can choose **Force update**.
- Apps that can't be updated from Tether yet say so on their sheet.

**Tether updates itself**
- **Tether on the PC:** Update downloads and installs it, then Tether restarts on the PC. The phone reconnects by itself after a few seconds. In the PC window, the title bar's "Update" pill does the same.
- **Tether on this phone:** Update downloads the new APK with progress, then Android's installer opens: press **Install**. The first time, Android asks you to allow installing from Tether.
- Settings → About shows both, with **Check for updates**.

This is the last version of Tether you need to install by hand (PC and phone).

---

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
