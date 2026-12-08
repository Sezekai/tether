# Tether design: "Night candy"

Tether's own look. It follows the structure of the shared guideline (one look engine, an Appearance screen, theme files in the same format, a log, the keyboard shortcuts popup), but **it deliberately doesn't look like the other apps.** The owner asked for something new: still dark, with nice colours, but playful.

STANDARDS.md (Tether's copy) still wins on behaviour: files, data, progress, keys, settings.

## The idea

Tether is a remote control you grab from the sofa. It should feel friendly and tactile, like sweets in a jar: deep plum-ink surfaces, candy-coloured sections, round chunky shapes, buttons that squish when you press them, and a rounded font.

## Default look

| Part | Default |
| --- | --- |
| Background | **Night candy** (deep plum-ink) |
| Candy colour (accent) | **Bubblegum**: grape → pink → peach (`#9b7bff` → `#ff6fb1` → `#ffb36b`), 120° |
| Text font | **Nunito** 14 px (rounded) |
| Heading font | **Fredoka** (rounded, bubbly) |
| Corners | **Bubbly**: 14 px controls, 24 px cards; buttons and pills are fully round |
| Spacing | **Cosy**: 38 px controls, 44 px rows |
| Buttons | **Candy**: the main button has a chunky darker edge underneath, like a sweet you can press |
| Motion | **Bouncy** (can be turned off) |

## Colour tokens (Night candy)

The same token names as the other apps, so theme files move between them.

| Token | Job | Value |
| --- | --- | --- |
| `ground` | Window background | `#120e1e` |
| `rail` | PC window's side rail | `#0d0a17` |
| `panel` | Cards, sheets, the status bar | `#1b152b` |
| `raised` | The phone's dock, chips | `#261e3b` |
| `raised2` | Normal buttons, progress tracks | `#31274b` |
| `field` | Text boxes | `#0f0b19` |
| `line` / `line2` | Borders | `#342a4c` / `#4a3d69` |
| `text` / `sec` / `faint` | Text | `#f7f3ff` / `#c2b8e2` / `#9e92c6` |
| `stage` | Behind pictures and videos | `#09070f` |
| `ok` / `warn` / `danger` | Done / needs attention / failed or deletes | `#6ef0a8` / `#ffd166` / `#ff6b8b` |

Every built-in background keeps `text`, `sec` and `faint` at **4.5:1 or better on `panel`** (checked by a test).

**Other backgrounds:** Midnight soda (blue), Berry jam (red-purple), Mint ink (teal), Cocoa (brown), Obsidian (the suite's neutral one).

**Other candy colours:** Sherbet, Lagoon, Grape soda, Lime fizz, Sunset, Cotton candy, and solid Pink, Grape, Mint. Or 1–4 stops of your own with a direction.

## Section colours (Tether's big difference)

Unlike the shared guideline, **colour is part of the fun here.** Each screen has its own candy colour:

| Screen | Colour |
| --- | --- |
| Home | Grape `#ab8cff` |
| Apps | Mint `#5ef0c2` |
| Files | Sky `#6cc8ff` |
| Clipboard | Lemon `#ffdf6b` |
| System | Coral `#ff8f6b` |
| Settings | Pink `#ff8fc8` |
| Look | Peach `#ffb36b` |

The section colour is used for the screen's **title bubble**, its item in the **dock or rail**, its **charts**, and a **soft wash** across the top-left of its feature cards. Each app on the Apps screen gets a colour from the candy palette (the suite's category colours), used for its icon bubble, its tile wash and its open switch.

State colours (`ok`, `warn`, `danger`) still mean only state.

## Shapes

- **Cards:** 24 px corners, 1 px border, and a soft diagonal wash of their colour when they have one. No drop shadows on cards.
- **Bubbles:** icons sit in rounded-square bubbles (34% radius) tinted with their colour. Screen titles, app icons, power buttons and stat cards all use them.
- **Buttons:** fully round. Primary = the candy gradient with a darker 3 px edge below (Candy style). Normal = `raised2` with a 2 px darker edge. Ghost, tinted (a colour wash with a coloured border), danger-ghost and danger.
- **Choices** (a few options): candy chips that wrap onto the next line, the chosen one tinted with a tick. Never cut off.
- **Pills:** fully round, coloured text on a tint of their colour, with a dot; the dot breathes when something is happening.
- **Open switch:** each app tile has a chunky switch: off is grey with a play icon; on is the app's colour with a power icon; a spinner while opening or closing.
- **Things that float** (the dock, dialogs, sheets, toasts, the transfer bubble) have soft shadows. Glow is not used.

## Layout

**Phone**
- A big friendly title: the section bubble, the title in Fredoka 25 px, one line on what the screen does.
- A **bottom bar** along the bottom edge (no gap): five items (Home, Apps, Files, Clipboard, System), each an icon with its label; the current one sits in a bubble of its section colour.
- While files copy, a **transfer bubble** floats just above the bar with a bar, %, elapsed and time left. Tap it for all copies.
- **Files open full screen:** swipe left and right through the folder, swipe down anywhere to close. Pictures and videos have a black full-screen view with nothing else on screen. Actions are same-size tiles, four to a row.
- Sheets slide up from the bottom with a grab handle.
- Settings and Look open from Home's tune button (and S).

**PC window**
- A 36 px title bar in `ground`: the logo, "Tether · Screen", status pills, and the window buttons.
- A 200 px **side bar**: Home, Apps, Files, System, then Look, Settings, Keys and Log at the bottom. Each item is its icon with its name beside it (and its key); the current one sits in a bubble of its section colour, others highlight on hover.
- Content is centred, up to 1500 px wide with at least 40 px margins; the page scrolls from anywhere. Cards flow two or three to a row; app tiles are at least 300 px so names fit.
- **Maximised:** the window is padded by Windows' resize border so nothing hangs off the screen.
- A 38 px **status bar** on every screen: what's running, its progress, Stop and Log.
- Sheets open as rounded dialogs in the middle.

## The progress display

Every task (opening an app, waking the PC, copying, searching, pairing codes) uses one component:

- A **chunky 12 px bar** (8 px compact) in the candy gradient with **moving diagonal stripes** while it runs, so it's clear it's alive. Unknown size: a sliding blob.
- The **%** beside it in tabular numbers (capped at 99% until truly done).
- Under it: "1:12 elapsed · about 0:52 left", or "working out time left…", or why the size isn't known.
- After 20 s with no progress the time line turns `warn` and says so.

## Motion

- Buttons and tiles **squish** to 96% when pressed and spring back (easeOutBack), and grow 1.5% on hover.
- The dock's active bubble springs to its new place.
- Screens fade and rise slightly when switched.
- Status dots breathe; progress stripes move; the wake button has ripples while waking.
- **Bouncy motion** can be turned off on the Look screen, and then everything is still.

## Logo and icons

- **Logo:** two white dots (the phone and the PC) joined by a curvy string, on a grape → pink → peach rounded square that fills the icon edge to edge, like the other apps' icons. Drawn by `tool/make_icons.py`, which writes the Windows icons (helper and window), Android icons (classic and adaptive) and `assets/logo.png`.
- **Interface icons:** Material Symbols, rounded style, everywhere. No emoji.

## Type

- **Nunito** for text (400, 600, 700, 800) and **Fredoka** for headings (500, 600, 700), both rounded, both SIL Open Font License, Latin subsets bundled.
- **JetBrains Mono** only in the log, paths and hex fields.
- Tabular numbers wherever digits line up.
- Text size: Small 13, Normal 14, Large 15, Larger 16.

## Appearance screen (Look)

- **Themes:** save the current look, switch, update, export, delete; import a `*.theme.json` from any of the owner's apps.
- **Preview:** buttons, pills, a progress bar, a tick box and a switch.
- **Background:** the presets, and every token (plus the three states) as a hex field, with a live readability check.
- **Candy colour:** presets, 1–4 stops of your own, direction, and text-on-candy (Auto, Dark, Light) with a contrast readout.
- **Fonts:** text and headings separately (Nunito, Fredoka, and Segoe UI, Bahnschrift, Calibri from Windows), and the text size.
- **Shapes and feel:** corners (Square, Soft, Bubbly, Round), spacing (Snug, Cosy, Roomy), buttons (Candy, Flat), outline width, bouncy motion.
- **Reset** brings back Night candy, Bubblegum, Nunito, Fredoka, Bubbly, Cosy, Candy and motion on. Saved themes stay.

## Theme file

The shared `*.theme.json` format (version 1), so themes move between apps. Tether adds a `"tether"` block (preset names, heading font, button style, corners and spacing names, motion), which other apps ignore. Tether's Candy button style is written as `"glow"` for the other apps, and Flat as `"flat"`.

## Not in this world

- Glass and blur.
- Drop shadows on cards (only floating things have them).
- Gradient text.
- Uppercase kicker labels.
- Illustrations in empty states (a bubble icon and one friendly sentence instead).
- Sideways scrolling, except the deliberate horizontal chip rows on the phone.
- Windows pop-up dialogs, or a native menu bar.
