// floatview: a small chromeless browser window that floats above every other window.
//
//   ./build.sh
//   ./floatview http://localhost:8233 --size 380x520 --pos 40,80
//   ./floatview --selftest          (checks the claims in GUIDE.md and exits 0 or 1)
//
// Why it exists: a demo's controls stay on top while you watch their effects in the windows below.
import Cocoa
import WebKit

let version = "0.2.1"

// ---- command line -------------------------------------------------------------------------
var urlText = "about:blank"
var windowWidth: CGFloat = 380
var windowHeight: CGFloat = 520
var topLeftOffset: (x: CGFloat, y: CGFloat)? = nil   // distance from the chosen screen's top-left
var screenNumber: Int? = nil                          // 1 = the first screen, as `--screen 1`
var windowAlpha: CGFloat = 1.0
var selfTest = false
var sizeGiven = false      // --size on the command line beats a hint from the page
var fitHeight = false      // --fit: the window height follows the page

let usage = """
floatview \(version): a chromeless browser window that floats above every other window.

usage: floatview [URL] [--size WxH] [--fit] [--pos X,Y] [--screen N] [--opacity 0.1-1]
       floatview --selftest

  URL        host:port is fine; http:// is added. Default: about:blank
  --size     window size in points, default 380x520
  --fit      keep the height matched to the page as its content grows and shrinks
  --pos      distance from the top-left of the screen, default: bottom-right corner
  --screen   which display, 1 = the first listed in System Settings; default: the one with keyboard focus
  --opacity  0.1 to 1
  --selftest check window level, page size hint, new-window links, alert(), copy and paste, then exit

A page can suggest its own size:  <meta name="floatview-size" content="340x480">
or let the height follow its content:  content="340x auto".  An explicit --size wins over the page.

Drag the dark strip at the top to move the window; drag an edge to resize.
x, Cmd+W or Cmd+Q quits; the round arrow reloads. Esc goes to the page.  Keys: Cmd+R reload, Cmd+[ and Cmd+] back and forward,
Cmd+C/V/X/A/Z copy, paste, cut, select all, undo, Cmd+W or Cmd+Q quits.
"""

var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
    let arg = args.removeFirst()
    func next() -> String { args.isEmpty ? "" : args.removeFirst() }
    switch arg {
    case "--size":
        let parts = next().split(separator: "x").compactMap { Double($0) }
        if parts.count == 2 { windowWidth = CGFloat(parts[0]); windowHeight = CGFloat(parts[1]); sizeGiven = true }
        else { FileHandle.standardError.write(Data("floatview: --size wants WIDTHxHEIGHT, e.g. 380x520\n".utf8)); exit(2) }
    case "--pos":
        let parts = next().split(separator: ",").compactMap { Double($0) }
        if parts.count == 2 { topLeftOffset = (CGFloat(parts[0]), CGFloat(parts[1])) }
        else { FileHandle.standardError.write(Data("floatview: --pos wants X,Y, e.g. 40,80\n".utf8)); exit(2) }
    case "--screen":
        guard let n = Int(next()), n >= 1, n <= NSScreen.screens.count else {
            FileHandle.standardError.write(Data("floatview: --screen wants 1 to \(NSScreen.screens.count)\n".utf8)); exit(2)
        }
        screenNumber = n
    case "--opacity":
        guard let v = Double(next()), v >= 0.1, v <= 1 else {
            FileHandle.standardError.write(Data("floatview: --opacity wants 0.1 to 1\n".utf8)); exit(2)
        }
        windowAlpha = CGFloat(v)
    case "--selftest": selfTest = true
    case "--fit": fitHeight = true
    case "--version": print(version); exit(0)
    case "-h", "--help": print(usage); exit(0)
    default:
        if arg.hasPrefix("-") { FileHandle.standardError.write(Data("floatview: unknown option \(arg)\n\(usage)\n".utf8)); exit(2) }
        urlText = arg.contains("://") || arg == "about:blank" ? arg : "http://" + arg
    }
}

// ---- window pieces ------------------------------------------------------------------------
// A borderless window refuses keyboard focus unless told otherwise; the web page needs typing.
// It also has no menu bar to carry Copy and Paste, so the common keys are handled here.
final class FloatingPanel: NSPanel {
    var onReload: () -> Void = {}
    var onBack: () -> Void = {}
    var onForward: () -> Void = {}

    override var canBecomeKey: Bool { true }
    // Esc is left to the page (it closes dialogs and cancels edits), so an accidental press can't end a demo.
    override func cancelOperation(_ sender: Any?) {}

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let key = event.charactersIgnoringModifiers else { return super.performKeyEquivalent(with: event) }
        switch key {
        case "c": return NSApp.sendAction(NSSelectorFromString("copy:"), to: nil, from: self)
        case "v": return NSApp.sendAction(NSSelectorFromString("paste:"), to: nil, from: self)
        case "x": return NSApp.sendAction(NSSelectorFromString("cut:"), to: nil, from: self)
        case "a": return NSApp.sendAction(NSSelectorFromString("selectAll:"), to: nil, from: self)
        case "z": return NSApp.sendAction(NSSelectorFromString("undo:"), to: nil, from: self)
        case "r": onReload(); return true
        case "[": onBack(); return true
        case "]": onForward(); return true
        case "w", "q": NSApp.terminate(nil); return true
        default: return super.performKeyEquivalent(with: event)
        }
    }
}

// The thin strip at the top that you drag the window by.
final class DragStrip: NSView {
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.12, alpha: 0.92).setFill()
        bounds.fill()
    }
}

func log(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }

final class AppDelegate: NSObject, NSApplicationDelegate, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    var panel: FloatingPanel!
    var webView: WKWebView!
    var events: [String] = []     // what the page asked for, kept for --selftest
    let stripHeight: CGFloat = 20
    var following = false         // is the height following the page right now?
    var lastContentHeight: CGFloat = 0

    // Runs in the page. Reports the size hint once, then the content height whenever it changes.
    let pageScript = """
        (function () {
          var post = function (m) { window.webkit.messageHandlers.floatview.postMessage(m) };
          var meta = document.querySelector('meta[name="floatview-size"]');
          post({ hint: meta ? meta.content : "" });
          var last = -1, timer = null;
          var report = function () {
            // The bottom of the lowest visible child, not the body's own height: in quirks mode (a page
            // with no doctype) the body stretches to fill the window and would never shrink.
            var cs = getComputedStyle(document.body), bottom = 0;
            Array.prototype.forEach.call(document.body.children, function (el) {
              var st = getComputedStyle(el);
              if (st.display === "none" || st.position === "fixed" || st.position === "absolute") return;
              bottom = Math.max(bottom, el.getBoundingClientRect().bottom + window.scrollY + parseFloat(st.marginBottom));
            });
            var h = Math.ceil(bottom + parseFloat(cs.paddingBottom) + parseFloat(cs.marginBottom));
            if (h !== last) { last = h; post({ height: h }); }
          };
          new ResizeObserver(function () { clearTimeout(timer); timer = setTimeout(report, 40) }).observe(document.body);
          report();
        })();
        """

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if let hint = body["hint"] as? String, !hint.isEmpty, !sizeGiven {
            // "340x480" fixes both; "340x auto" fixes the width and lets the height follow the content.
            let parts = hint.lowercased().split(separator: "x").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, let w = Double(parts[0]) {
                if let h = Double(parts[1]) { resizeWindow(width: CGFloat(w), height: CGFloat(h) + 0) }
                else if parts[1] == "auto" { resizeWindow(width: CGFloat(w), height: nil); following = true }
                events.append("size hint: \(hint)")
            }
        }
        if let h = (body["height"] as? NSNumber)?.doubleValue {
            lastContentHeight = CGFloat(h)
            if following || fitHeight { resizeWindow(width: nil, height: CGFloat(h) + stripHeight) }
        }
    }

    // Resize keeping the top-left corner where it is, and keep the window on its screen.
    func resizeWindow(width: CGFloat?, height: CGFloat?) {
        var frame = panel.frame
        let visible = (panel.screen ?? NSScreen.main!).visibleFrame
        let newW = min(max(width ?? frame.width, panel.minSize.width), visible.width)
        let newH = min(max(height ?? frame.height, panel.minSize.height), visible.height)
        let top = frame.maxY
        frame.size = NSSize(width: newW, height: newH)
        frame.origin.y = top - newH
        if frame.minY < visible.minY { frame.origin.y = visible.minY }
        if frame.maxX > visible.maxX { frame.origin.x = visible.maxX - newW }
        panel.setFrame(frame, display: true, animate: false)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Pick the display: --screen N, else the one with keyboard focus.
        let screen = (screenNumber.map { NSScreen.screens[$0 - 1] } ?? NSScreen.main!).visibleFrame
        // Default position: bottom-right corner, with a margin. Always keep it on the chosen screen.
        var origin = NSPoint(x: screen.maxX - windowWidth - 24, y: screen.minY + 24)
        if let p = topLeftOffset {
            origin = NSPoint(x: screen.minX + p.x, y: screen.maxY - p.y - windowHeight)
        }
        origin.x = min(max(origin.x, screen.minX), max(screen.minX, screen.maxX - windowWidth))
        origin.y = min(max(origin.y, screen.minY), max(screen.minY, screen.maxY - windowHeight))

        panel = FloatingPanel(
            contentRect: NSRect(origin: origin, size: NSSize(width: windowWidth, height: windowHeight)),
            styleMask: [.borderless, .resizable, .nonactivatingPanel],   // nonactivating: clicks don't pull focus from your demo
            backing: .buffered, defer: false)
        panel.level = .floating                       // above ordinary windows
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]   // every Space, and over full-screen apps
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.alphaValue = windowAlpha
        panel.hasShadow = true
        panel.minSize = NSSize(width: 200, height: 120)
        panel.contentView!.wantsLayer = true
        panel.contentView!.layer?.cornerRadius = 8
        panel.contentView!.layer?.masksToBounds = true

        let content = panel.contentView!

        // A small script tells the app what the page wants: its <meta name="floatview-size"> hint and,
        // while the height is following the content, how tall the content is.
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "floatview")
        config.userContentController.addUserScript(WKUserScript(source: pageScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: windowWidth, height: windowHeight - stripHeight),
                            configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.uiDelegate = self
        webView.navigationDelegate = self
        content.addSubview(webView)

        panel.onReload = { [weak self] in self?.webView.reload() }
        panel.onBack = { [weak self] in self?.webView.goBack() }
        panel.onForward = { [weak self] in self?.webView.goForward() }

        let strip = DragStrip(frame: NSRect(x: 0, y: windowHeight - stripHeight, width: windowWidth, height: stripHeight))
        strip.autoresizingMask = [.width, .minYMargin]
        content.addSubview(strip)

        func button(_ title: String, _ action: Selector, x: CGFloat) -> NSButton {
            let b = NSButton(title: title, target: self, action: action)
            b.isBordered = false
            b.contentTintColor = .white
            b.font = .systemFont(ofSize: 13)
            b.frame = NSRect(x: x, y: 0, width: 24, height: stripHeight)
            return b
        }
        strip.addSubview(button("✕", #selector(closeApp), x: 2))
        strip.addSubview(button("↻", #selector(reload), x: 26))

        panel.orderFrontRegardless()
        panel.makeKey()

        if selfTest {
            // A secure-context page (localhost) so clipboard and friends behave as they do for a real demo.
            webView.loadHTMLString(selfTestPage, baseURL: URL(string: "http://localhost/"))
        } else if let url = URL(string: urlText) {
            webView.load(URLRequest(url: url))
        }
    }

    @objc func closeApp() { NSApp.terminate(nil) }
    @objc func reload() { webView.reload() }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    // ---- what a page can ask for -----------------------------------------------------------
    // A link with target="_blank" or window.open() asks for a new window. A bare WKWebView ignores
    // it silently, so send it to the default browser: the demo's "see its history" link opens the
    // Temporal UI beside the panel.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            events.append("open: \(url.absoluteString)")
            if !selfTest { NSWorkspace.shared.open(url) }
        }
        return nil
    }

    // alert() and confirm() are also silent without a delegate, so a page's "that answer was rejected"
    // message would vanish. Show them as a sheet on the panel.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        events.append("alert: \(message)")
        if selfTest { completionHandler(); return }
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: panel) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        events.append("confirm: \(message)")
        if selfTest { completionHandler(true); return }
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: panel) { completionHandler($0 == .alertFirstButtonReturn) }
    }

    // A page that fails to load (server not up yet) should say so, not stay blank.
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if selfTest { return }
        let shown = urlText.replacingOccurrences(of: "<", with: "&lt;")
        webView.loadHTMLString("""
            <body style="font:14px -apple-system,sans-serif;background:#141414;color:#ddd;padding:20px">
            <p>Could not open <code>\(shown)</code></p><p style="color:#999">\(error.localizedDescription)</p>
            <p style="color:#999">Start the server, then press the round arrow (or Cmd+R).</p></body>
            """, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if selfTest && !selfTestStarted { selfTestStarted = true; runSelfTest() }
    }

    // ---- --selftest --------------------------------------------------------------------------
    var selfTestStarted = false
    let selfTestPage = """
        <meta name="floatview-size" content="320x auto">
        <body style="margin:0"><div style="height:200px"><input id=box value="" style="width:80%"><a id=blank target=_blank href="http://example.invalid/blank">link</a></div></body>
        """

    func eval(_ js: String, _ then: @escaping (Any?) -> Void) {
        webView.evaluateJavaScript(js) { value, _ in then(value) }
    }

    func runSelfTest() {
        var failures: [String] = []
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print((ok ? "ok    " : "FAIL  ") + name + (detail.isEmpty ? "" : " (\(detail))"))
            if !ok { failures.append(name) }
        }

        // 1. The window floats and is on a screen.
        let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        let mine = windows.first { ($0["kCGWindowNumber"] as? Int) == panel.windowNumber }
        let layer = mine?["kCGWindowLayer"] as? Int ?? -1
        check("window sits at the floating level", layer == Int(CGWindowLevelForKey(.floatingWindow)), "layer \(layer)")
        check("window is on a screen", NSScreen.screens.contains { $0.frame.intersects(panel.frame) })
        check("window can join every Space and sit over full-screen apps",
              panel.collectionBehavior.contains(.canJoinAllSpaces) && panel.collectionBehavior.contains(.fullScreenAuxiliary))

        // 2. A target=_blank link and window.open() are routed out, not swallowed.
        eval("document.getElementById('blank').click(); window.open('http://example.invalid/w'); 1") { _ in
            // 3. alert() reaches the delegate.
            self.eval("setTimeout(function(){ alert('hello from the page') }, 0); 1") { _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    // The page's size hint: 320 wide, height follows the 200-point content plus the 20-point strip.
                    check("page size hint sets the width", abs(self.panel.frame.width - 320) < 1, "width \(self.panel.frame.width)")
                    check("'auto' height follows the content", abs(self.panel.frame.height - 220) < 2, "height \(self.panel.frame.height)")
                    check("target=_blank link is handed on", self.events.contains("open: http://example.invalid/blank"), self.events.joined(separator: "; "))
                    check("window.open is handed on", self.events.contains("open: http://example.invalid/w"))
                    check("alert() reaches the app", self.events.contains("alert: hello from the page"))
                    self.panel.cancelOperation(nil)          // what Esc does to a window
                    check("Esc does not quit or hide the window", self.panel.isVisible)

                    // 4. Copy and paste work from the keyboard. The clipboard is put back afterwards.
                    let pb = NSPasteboard.general
                    let saved: [[(NSPasteboard.PasteboardType, Data)]] = (pb.pasteboardItems ?? []).map { item in
                        item.types.compactMap { t in item.data(forType: t).map { (t, $0) } }
                    }
                    func key(_ c: String) {
                        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                 windowNumber: self.panel.windowNumber, context: nil,
                                                 characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: 0)!
                        _ = self.panel.performKeyEquivalent(with: e)
                    }
                    self.panel.makeKey()
                    self.eval("var b=document.getElementById('box'); b.value='copy me'; b.focus(); 1") { _ in
                        key("a"); key("c")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            self.eval("document.getElementById('box').value=''; document.getElementById('box').focus(); 1") { _ in
                                key("v")
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                    self.eval("document.getElementById('box').value") { value in
                                        check("Cmd+A, Cmd+C, Cmd+V round trip", (value as? String) == "copy me", "got \(String(describing: value))")
                                        pb.clearContents()
                                        for item in saved {
                                            let restored = NSPasteboardItem()
                                            for (t, d) in item { restored.setData(d, forType: t) }
                                            pb.writeObjects([restored])
                                        }
                                        print(failures.isEmpty ? "all checks passed" : "\(failures.count) check(s) failed")
                                        exit(failures.isEmpty ? 0 : 1)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)          // no Dock icon, no menu bar
let delegate = AppDelegate()
app.delegate = delegate
app.run()
