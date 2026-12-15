# Tether: product notes

## Who and what it's for

One owner with a Windows laptop upstairs (Lenovo IdeaPad Gaming 3, wired to a Virgin Media Hub) and an Honor Magic V3 phone downstairs. Several of their apps (Shiori, Sable, Ginkgo, Kestrel, Vesper, Docket…) have phone companions that only work while the PC app is open, and the owner doesn't want to go upstairs to open them or leave them running all the time.

Tether lets the phone **wake the PC, open and close its apps, see what's running and how hard the PC is working, browse and copy files both ways, and share the clipboard**, all over the home network.

## The parts

- **The helper** (`Tether.exe`): C# / .NET 9, compiled ahead of time (Native AOT). It sits in the tray, starts when the owner logs in, and idles at a few MB. It holds a small web server on the home network (port 47821) and answers "TETHER?" on UDP 47820 so the phone can find it.
- **The Tether window** (`Window\TetherWindow.exe`): Flutter. It opens only when the tray icon is clicked (or Tether.exe is run again), talks to the helper on this PC, and closes completely when shut. It's where phones are paired and PC-only settings live.
- **The phone app** (`Tether-vX-android.apk`): the same Flutter code, laid out for the phone.

## Decisions for this app (STANDARDS.md "App chooses" and "When relevant")

- **Toolkit:** C# Native AOT for the always-on helper (smallest memory, instant start); Flutter for the window and phone, sharing all screens.
- **Waking:** Wake-on-LAN "magic packets" from the phone to every network card the PC reported when paired (wired first), sent to the whole network and the PC's subnet on ports 9 and 7. Tested by the owner: works from sleep over Ethernet, not from hibernate.
- **Keeping awake:** the helper asks Windows to stay awake while the phone is using Tether, a file is copying or a search is running, an app is opening, an app set to "while it's open" is open (Claude), or something on the network is connected to an app set to "while in use" (Shiori). Otherwise the PC sleeps normally.
- **Sleep again when done (owner's choice):** after a wake that nobody at the PC touched, the helper puts the PC back to sleep once nothing has needed it for 10 min (5, 10, 20, 30 or 60). Any keyboard or mouse use at the PC turns this off until the next remote wake.
- **Locked PCs:** apps open behind the lock screen; nothing ever types the password.
- **Auto-close:** per app, "close when nothing is connected for X min", only for apps Tether itself opened.
- **Readiness:** an app is "ready" when its window appears (default), its server answers on a port, or simply when it starts.
- **Adding apps:** from the phone, only programs in the PC's Start menu; any program file from the Tether window on the PC. On first run the helper adds the owner's apps that sit beside it (`E:\Pictures\<App>\App\<App>.exe`) and Claude.
- **Files the phone can see:** every drive, or only chosen folders; Windows, program folders, ProgramData and AppData are always hidden, as are system and hidden files.
- **Search:** walks the folders live and streams matches with progress (up to 500 matches). It doesn't use the Windows Search index, which can't be read from a Native AOT program without large COM wrappers.
- **Thumbnails and icons:** Windows' own (the same as File Explorer), made by the Shell and sent as PNG.
- **Copies:** one at a time, the rest queue. Files to the phone go to **Downloads/Tether** (Android picks "name (1)" if the name is taken). Files to the PC arrive as a hidden `.part` file, then get a free name (" (2)") so nothing is overwritten. Copies to the phone resume from where they stopped.
- **Clipboard:** text both ways; pictures both ways (the PC's picture can be saved on the phone; a phone picture can be put on the PC's clipboard). Recent text is kept on the phone (30 items).
- **Share to Tether (owner's choice):** files go to a chosen PC folder (Downloads by default, then the last one used); text can go to the PC's clipboard; a web link can open in the PC's browser.
- **Pairing:** a 6-digit code from the Tether window, valid 5 minutes or 5 wrong tries. Each phone gets its own token; the PC stores only a hash of it. A phone can forget itself; the PC can forget any phone.
- **Security on the network:** plain HTTP on the home network, every call needs the phone's token (or a local token that only works from this PC). The helper refuses to open anything but web links, refuses to end Windows' own processes, and can't run arbitrary commands.
- **Task Manager:** measured only while the phone is looking at it, once a second, then it stops 15 s later. GPU readings come from NVIDIA's own nvml.dll. (Asking the GPU can wake it briefly on a laptop; that's why it only happens while the System screen is open.)
- **Updates:** at startup and every 12 hours the phone app and the PC window ask GitHub's API for the latest release of Sezekai/tether. A newer one shows a card on Home (and a pill in the PC window's title bar) whose Update button opens the release page in the browser; nothing is downloaded by Tether. Later hides it until a newer version. Settings → About shows the version, the result and Check now.
- **Storage format:** JSON (settings, apps, phones, move log); everything is small, so it all lives in `%LOCALAPPDATA%\Tether`.

## Differences from the standards, with reasons

- **Design:** Tether has its own look (DESIGN.md), at the owner's request.
- **Package:** a zipped folder with two programs (`App\Tether.exe` and `App\Window\…`), because the window is a Flutter app with its own DLLs.
- **Start with Windows:** a shortcut in the Startup folder (no admin, no registry).
- **Firewall:** Windows asks the first time the helper listens; a button in the window adds a private-network rule (Windows asks for permission).
- **Safe mode:** not built. The helper has no risky features to turn off.
- **Pause/resume:** copies can be stopped and resumed (to the phone); searches can be stopped, not paused.
- **Review before moving:** not needed; moves are single, chosen actions, all logged with Undo.
- **GPU chip:** not shown (no GPU jobs); the GPU appears on the System screen instead.
- **Window snapping:** the title bar is drawn by the app (window_manager): snapping and dragging work, the snap-layout flyout doesn't.

## Never in it

- Typing or storing the Windows password.
- Running commands, scripts or installers on the PC from the phone.
- Permanently deleting anything.
- Reaching the PC from outside the home network (a possible later addition with Tailscale).
