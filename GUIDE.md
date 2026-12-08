# Guide: floatview

One Swift file (`floatview.swift`, about 330 lines), built with `swiftc` from the Command Line Tools.
No Xcode project, no packages, no network.

## How it works
- A borderless `NSPanel` at `.floating` level holding a `WKWebView` (the WebKit macOS ships).
- `.canJoinAllSpaces` + `.fullScreenAuxiliary` ask macOS to show it on every Space and over full-screen apps.
- `.nonactivatingPanel`: clicking it doesn't make floatview the active app, so your presenting app keeps
  focus. The panel still becomes the key window, so typing works.
- The app has no menu bar (accessory app), so the panel handles Cmd+C/V/X/A/Z/R/[/]/W/Q itself. Esc is deliberately not handled: pages use it, and quitting on it
  ended a demo by accident (0.2.0).
- A small script injected into the page reports its `floatview-size` hint and its content height
  (a `ResizeObserver`), so the window can follow the page.
- The page's own requests are handled: `window.open` and `target=_blank` go to the default browser,
  `alert()`/`confirm()` become sheets. Without these a bare `WKWebView` drops them silently.

## Options
```
floatview [URL] [--size WxH] [--fit] [--pos X,Y] [--screen N] [--opacity 0.1-1]
floatview --selftest | --version | --help
```
- Default window: 380x520 at the bottom-right of the display that has keyboard focus.
- `--screen N` picks a display (1 = the first). `--pos` counts from that display's top-left.
  The window is always kept on the chosen display.
- Size order: `--size` > the page's `floatview-size` hint > default. `--fit` keeps the height following
  the page even when no hint says so. Resizing keeps the top-left corner still and stays on screen.
- A bare `host:port` gets `http://`. Plain `http://localhost` loads (an unbundled binary has no
  App Transport Security).

## Making a page fit
```html
<meta name="floatview-size" content="340x auto">   <!-- width 340, height follows the content -->
<meta name="floatview-size" content="340x480">     <!-- both fixed -->
```
The height is the bottom of the lowest in-flow element, so it works with or without a doctype.
Elements that are `position: fixed` or `absolute` aren't counted. A page that sets `body {height:100%}`
pins its own height; use a fixed size there.

## What is tested (`./floatview --selftest`, exit 0 or 1)
It opens the real window and checks, in-process:
1. window layer is the floating level; window is on a screen; Space and full-screen flags are set;
2. the size hint sets the width and `auto` makes the height follow content;
3. a `target=_blank` link and `window.open()` reach the app, and `alert()` reaches the app;
4. Cmd+A, Cmd+C, Cmd+V round-trip text through the real pasteboard (your clipboard is restored after);
5. Esc doesn't quit or hide the window.

## What is not tested
- Over a real full-screen app or a Zoom/Teams share: the flags are set and the window is at the right
  level, but nobody has looked at it there yet.
- A Mac with one display; Intel Macs; macOS before 14 (built and run on macOS 26).
- Pages that use camera, microphone, file upload or downloads (no handlers for them).
- No sign-in is kept between runs: it has its own empty WebKit session, so a demo behind a login needs
  signing in inside the panel each time. Window size and place aren't remembered either.

## Known limits, by design
- No URL bar, tabs or bookmarks. It is a controller panel, not a browser: to go elsewhere, relaunch.
- One window per run.
- Not signed with a developer certificate; share the source or clear quarantine (see README).

## Changing the code
Everything is in `floatview.swift`, in this order: options, `FloatingPanel` (window and keys),
`DragStrip`, then `AppDelegate` (window set-up, the page script, resizing, the page's requests, the
self-test). Notes for edits:
- **A new option** is one `case` in the argument loop and a line in `usage`. Keep the error style: say
  what was wanted and exit 2.
- **A new key** is one `case` in `FloatingPanel.performKeyEquivalent`. Use `NSSelectorFromString` for
  responder actions the compiler doesn't know.
- **Something else a page can ask for** (file upload, camera, downloads) needs a `WKUIDelegate` or
  `WKNavigationDelegate` method; without one `WKWebView` drops the request silently, which is how
  `alert()` and new windows were lost in 0.1.
- **Anything you claim in the docs** should get a check in `runSelfTest`. It runs the real window, so
  it's a few seconds and needs a display; it restores the clipboard it uses.
- Bump `version` at the top, run `./package.sh`.

## How to read a failing self-test
Each line is `ok` or `FAIL name (detail)`; the exit status is 1 if any failed.
- *floating level* fails: the window isn't a `.floating` panel; check `panel.level`.
- *size hint* or *auto height* fails: the page script didn't report. Check the page has the meta tag, and
  remember a page can take a moment to lay out; the test waits 0.6 s.
- *link / window.open / alert* fails: the `WKUIDelegate` methods aren't being called; check `webView.uiDelegate`.
- *Cmd+A/C/V round trip* fails: the panel isn't the key window, or the key handler changed.

## Alternatives considered
- Chrome Document Picture-in-Picture: a page you write opens an always-on-top window holding an
  `<iframe>` of the demo. Chrome/Edge only, a click each time, and the demo must allow framing.
- `chrome --app=URL`: chromeless, but macOS has no always-on-top, so it needs a window-pinning tool.
- Electron/Tauri `alwaysOnTop`: works, heavier to build and ship.

## Packaging
`./package.sh` runs the self-test, builds, ad-hoc signs and writes `dist/floatview-<version>.zip`
(source, build script, docs, a prebuilt binary for this Mac's architecture).

## Next
Try it over a full-screen app and a screen share; remember size and place between runs; a signed,
notarised build if it gets wider use.
