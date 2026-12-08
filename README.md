# floatview

A small chromeless browser window that floats above every other window on macOS. Put a demo's
controls in it and watch their effects in the windows underneath.

![floatview showing a demo page, 340 wide, height following the page](docs/floatview-idle.png)

```
./floatview http://localhost:8233                       # bottom-right, 380x520
./floatview localhost:8765 --size 340x480 --pos 40,80   # fixed size and place
./floatview localhost:8765 --fit                        # height follows the page
./floatview --selftest                                  # checks the claims below
```

## Install

You need a Mac and the Command Line Tools (`xcode-select --install`). No Xcode, no packages.

```
./build.sh          # swiftc, a few seconds
./floatview --help
```

A prebuilt `floatview` for Apple silicon is in the zip. A file that came by email, chat or download is
quarantined, so macOS will refuse to run it: either build it (above) or clear the flag with
`xattr -d com.apple.quarantine floatview`.

## Using it for a demo

1. Bring the demo up (for a Temporal demo: `tsvc up <demo> --no-open`) and open the pages you want to
   show underneath: the Temporal UI, a terminal, slides.
2. Start the panel on the controller page: `./floatview localhost:8765`. A page that sets its own size
   (see below) needs no flags.
3. Drag it to a quiet corner, or place it from the start with `--pos` and `--screen`.
4. Click its buttons as you talk; the windows below show the consequences.
5. Cmd+W, Cmd+Q or the ✕ closes it (Esc is left to the page). Run it again before each demo: it keeps nothing between runs.

Share your screen from the windows underneath, not from the panel: it is its own window, so check once
before a call that your screen-sharing tool includes it (not yet tried here).

## If something is off

| You see | Try |
|---|---|
| macOS says the file is damaged or from an unidentified developer | `xattr -d com.apple.quarantine floatview`, or build it yourself with `./build.sh` |
| A message "Could not open ..." | the server isn't up; start it, then press the round arrow or Cmd+R |
| It opened on the wrong display | `--screen 1`, `--screen 2`; the default is the display with keyboard focus |
| The panel is too short or too tall | the page can set `floatview-size`; or pass `--size WxH` or `--fit` |
| A link does nothing | it opens in your default browser, which may be behind other windows |
| Copy or paste does nothing | click inside the field first; the keys go to whatever has focus in the page |
| `swiftc: command not found` | `xcode-select --install` |

## What you get

- Always on top, on every Space and over full-screen apps. No Dock icon, no menu bar, no title bar.
- Clicking it doesn't take focus from the app you're presenting, but typing and pasting work.
- Drag the dark strip to move it; drag an edge to resize. ✕, Cmd+W or Cmd+Q quits, ↻ reloads. Esc goes to the page, so it can't end a demo by accident.
- Keys: Cmd+R reload, Cmd+[ and Cmd+] back and forward, Cmd+C/V/X/A/Z, Cmd+W or Cmd+Q quits.
- `target="_blank"` links and `window.open()` open in your default browser (a demo's "see its history"
  link opens the Temporal UI beside the panel). `alert()` and `confirm()` show as a sheet.
- A page can set the window's size: `<meta name="floatview-size" content="340x480">`, or
  `content="340x auto"` to fix the width and let the height follow the content. `--size` beats the hint.
- If the server isn't up yet it says so; press ↻ once it is.

More in [GUIDE.md](GUIDE.md): options, how it works, what was and wasn't tested, alternatives.

## Status

Version 0.2.0, alpha. `./floatview --selftest` passes on macOS 26 (Apple silicon). Not tried yet: a Zoom or
Teams screen share, a Mac with one display, Intel Macs, macOS before 14. Issues and ideas: tell Rob.
