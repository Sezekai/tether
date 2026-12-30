# Tether

Open, close and watch your PC from your phone.

- **Wake the PC** from sleep, and let it go back to sleep by itself when you're done.
- **Open and close your apps** (Shiori, Ginkgo, Kestrel, Claude, anything) with a progress bar while they start. They can keep the PC awake while they're in use, and close themselves when nothing has been connected for a while.
- **Task Manager on your phone:** CPU, memory, GPU, disk, network, battery, drives, and every running program (end the ones that hang).
- **Files:** browse every drive, search, preview pictures, videos and text, copy to the phone, send from the phone, open on the PC, rename, move (with undo) and send to the Recycle Bin.
- **Clipboard:** text and pictures both ways, with recent history.
- **Share to Tether:** from any Android app, send files to a PC folder, text to the PC's clipboard, or a link to the PC's browser.
- **Power:** lock, screen off, sleep, restart, shut down.

## Install

**On the PC**
1. Download `Tether-vX.Y.Z-windows.zip` from the latest release and unzip it to `E:\Pictures` (you get `E:\Pictures\Tether\App\…`).
2. Run `E:\Pictures\Tether\App\Tether.exe`. A tray icon appears by the clock and the Tether window opens.
3. If Windows asks about the firewall, allow Tether on **private networks**. (If you missed it: Home → Allow through firewall.)
4. Tether starts by itself when you log in from now on (Settings → Start with Windows).

**On the phone**
1. Install `Tether-vX.Y.Z-android.apk` from the same release.
2. Open it and tap **Find my PC** while on the home Wi-Fi.
3. On the PC, choose **Make a pairing code** (Home, or right-click the tray icon → Pair a phone) and type the 6 digits on the phone.

**Waking from sleep** works while the laptop is asleep (not hibernating or off) with the charger and network cable plugged in. Turn off Windows "Fast startup", set "Hibernate after" to Never, and in Device Manager let the Realtek Ethernet adapter wake the computer with a magic packet.

## Update

Tether updates itself and your PC apps: when there's a new version, the **Updates** card on Home (and the Update pill in the PC window's title bar) downloads and installs it, with progress. Settings → About has **Check for updates**. Tether on the PC restarts by itself; on the phone, Android's installer opens.

An app can be updated from Tether when its program folder has an `app-info.json` (see UPDATES.md in app-standards; Tether follows kit 1.3). Tether closes it properly with `<app>.exe --quit`, swaps its `App` folder using the release's own `apply-update.ps1`, and opens it again.

By hand: replace the `App` folder with the new one (quit Tether from the tray first), and install the new APK over the old one. Settings, paired phones and apps are kept.

## Where things live

| What | Where |
| --- | --- |
| The programs | `E:\Pictures\Tether\App\Tether.exe` (helper) and `App\Window\TetherWindow.exe` (window) |
| Settings, paired phones, app list, move log, appearance | `%LOCALAPPDATA%\Tether` (movable in Settings → Storage) |
| Logs | `%LOCALAPPDATA%\Tether\logs` |
| Start with Windows | a shortcut in your Startup folder |
| On the phone: copied files | `Downloads/Tether` |

`TETHER_ROOT`, `TETHER_DATA` and `TETHER_PORT` replace the root, the data folder and the port (for tests).

## Keys (PC window)

| Key | Does |
| --- | --- |
| K | Keyboard shortcuts |
| 1 – 5 | Home, Apps, Files, System… |
| / or Ctrl+F | Search files |
| S | Settings |
| L | Log |
| M | Hide the rail |
| H | Hide the rail and status bar |
| F, F11 | Full screen |
| Esc, mouse back | Close or go back |
| Backspace | Up one folder (Files) |
| Ctrl+Z | Undo the last move or rename (Files) |
| + − | Thumbnail size (Files, grid) |

## How it works

The helper (C#, .NET 9 Native AOT) runs a small web server on port 47821 that only answers paired phones (each has its own token) and the Tether window on the same PC. The phone finds the PC with a UDP "TETHER?" on port 47820, and wakes it with Wake-on-LAN packets sent to the network cards the PC reported when paired. See PRODUCT.md for every decision and DESIGN.md for the look.

## Building (developer)

- Flutter 3.50 (`flutter test`, `flutter build windows`, `flutter build apk`).
- .NET 9 SDK with the C++ build tools for Native AOT: `dotnet publish agent -c Release -r win-x64`.
- `python tool/make_icons.py` redraws every icon from the logo.
- `flutter test test/screens_test.dart` draws every screen with sample data into `build/shots`.
- Self-tests: `Tether.exe --selftest` drives the real helper over the network; `TetherWindow.exe --selftest` draws every screen against a running helper, as the PC and as a phone. GitHub Actions runs both on every push to `main` and publishes a release when they pass.
