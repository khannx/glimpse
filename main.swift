//
//  Glimpse
//  Copyright (c) 2026 N Khan. MIT License.
//
//  A minimal, dependency-free macOS markdown viewer.
//  Built entirely on Apple's own frameworks (AppKit + WebKit) —
//  no third-party libraries, no package manager, no network access.
//

import Cocoa
import WebKit
import UniformTypeIdentifiers
import Darwin

// MARK: - Markdown -> HTML renderer

enum MarkdownRenderer {

    static func render(_ markdown: String) -> String {
        var html = ""
        var inCodeBlock = false
        var codeBlockLang = ""
        var listStack: [Character] = []
        var inBlockquote = false
        var paragraphBuffer: [String] = []
        var tableBuffer: [String] = []

        func flushParagraph() {
            if !paragraphBuffer.isEmpty {
                let text = paragraphBuffer.joined(separator: " ")
                html += "<p>\(inlineFormat(text))</p>\n"
                paragraphBuffer.removeAll()
            }
        }

        func parseCells(_ line: String) -> [String] {
            var s = line.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("|") { s = String(s.dropFirst()) }
            if s.hasSuffix("|") { s = String(s.dropLast()) }
            return s.components(separatedBy: "|")
        }

        func flushTable() {
            guard !tableBuffer.isEmpty else { return }
            let rows = tableBuffer
            tableBuffer.removeAll()
            guard rows.count >= 2 else {
                paragraphBuffer.append(contentsOf: rows)
                return
            }
            let sepCells = parseCells(rows[1])
            let isSep = !sepCells.isEmpty && sepCells.allSatisfy {
                let t = $0.trimmingCharacters(in: .whitespaces)
                return !t.isEmpty && t.allSatisfy({ $0 == "-" || $0 == ":" })
            }
            guard isSep else {
                paragraphBuffer.append(contentsOf: rows)
                return
            }
            html += "<table>\n<thead>\n<tr>\n"
            for h in parseCells(rows[0]) {
                html += "<th>\(inlineFormat(h.trimmingCharacters(in: .whitespaces)))</th>\n"
            }
            html += "</tr>\n</thead>\n<tbody>\n"
            for i in 2..<rows.count {
                html += "<tr>\n"
                for cell in parseCells(rows[i]) {
                    html += "<td>\(inlineFormat(cell.trimmingCharacters(in: .whitespaces)))</td>\n"
                }
                html += "</tr>\n"
            }
            html += "</tbody>\n</table>\n"
        }

        func closeLists() {
            while let last = listStack.popLast() {
                html += last == "u" ? "</ul>\n" : "</ol>\n"
            }
        }

        func closeBlockquote() {
            if inBlockquote {
                html += "</blockquote>\n"
                inBlockquote = false
            }
        }

        let lines = markdown.components(separatedBy: "\n")

        for line in lines {

            // Fenced code blocks
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                flushTable()
                flushParagraph()
                closeLists()
                closeBlockquote()
                if inCodeBlock {
                    html += "</code></pre>\n"
                    inCodeBlock = false
                    codeBlockLang = ""
                } else {
                    inCodeBlock = true
                    codeBlockLang = String(line.trimmingCharacters(in: .whitespaces).dropFirst(3))
                    html += "<pre><code class=\"language-\(escapeHTML(codeBlockLang))\">"
                }
                continue
            }

            if inCodeBlock {
                html += escapeHTML(line) + "\n"
                continue
            }

            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                flushTable()
                flushParagraph()
                closeLists()
                closeBlockquote()
                continue
            }

            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushTable()
                flushParagraph()
                closeLists()
                closeBlockquote()
                html += "<hr>\n"
                continue
            }

            if trimmed.hasPrefix("#") {
                flushTable()
                flushParagraph()
                closeLists()
                closeBlockquote()
                var level = 0
                for ch in trimmed {
                    if ch == "#" { level += 1 } else { break }
                }
                level = min(max(level, 1), 6)
                let text = String(trimmed.dropFirst(level)).trimmingCharacters(in: .whitespaces)
                html += "<h\(level)>\(inlineFormat(text))</h\(level)>\n"
                continue
            }

            if trimmed.hasPrefix(">") {
                flushTable()
                flushParagraph()
                closeLists()
                if !inBlockquote {
                    html += "<blockquote>\n"
                    inBlockquote = true
                }
                let text = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                html += "<p>\(inlineFormat(text))</p>\n"
                continue
            } else {
                closeBlockquote()
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
                flushTable()
                flushParagraph()
                if listStack.last != "u" {
                    closeLists()
                    html += "<ul>\n"
                    listStack.append("u")
                }
                let text = String(trimmed.dropFirst(2))
                html += "<li>\(inlineFormat(text))</li>\n"
                continue
            }

            if let itemText = matchOrderedListItem(trimmed) {
                flushTable()
                flushParagraph()
                if listStack.last != "o" {
                    closeLists()
                    html += "<ol>\n"
                    listStack.append("o")
                }
                html += "<li>\(inlineFormat(itemText))</li>\n"
                continue
            }

            closeLists()
            if trimmed.hasPrefix("|") {
                flushParagraph()
                tableBuffer.append(trimmed)
                continue
            }
            flushTable()
            paragraphBuffer.append(trimmed)
        }

        flushTable()
        flushParagraph()
        closeLists()
        closeBlockquote()
        if inCodeBlock {
            html += "</code></pre>\n"
        }

        return html
    }

    private static func matchOrderedListItem(_ line: String) -> String? {
        guard let dotRange = line.range(of: ". ") else { return nil }
        let prefix = line[line.startIndex..<dotRange.lowerBound]
        if prefix.isEmpty || !prefix.allSatisfy({ $0.isNumber }) { return nil }
        return String(line[dotRange.upperBound...])
    }

    private static func escapeHTML(_ s: String) -> String {
        var result = s
        result = result.replacingOccurrences(of: "&", with: "&amp;")
        result = result.replacingOccurrences(of: "<", with: "&lt;")
        result = result.replacingOccurrences(of: ">", with: "&gt;")
        return result
    }

    // Inline formatting: code spans, images, links, bold, italic.
    // Order matters: code spans first (so their contents aren't re-processed),
    // then images before links (image syntax is a superset of link syntax),
    // then bold before italic (so "**x**" isn't consumed by the italic rule first).
    private static func inlineFormat(_ text: String) -> String {
        var result = escapeHTML(text)

        result = replacePattern(result, pattern: "`([^`]+)`") { g in "<code>\(g[0])</code>" }
        result = replacePattern(result, pattern: "!\\[([^\\]]*)\\]\\(([^)]+)\\)") { g in
            "<img alt=\"\(g[0])\" src=\"\(g[1])\">"
        }
        result = replacePattern(result, pattern: "\\[([^\\]]*)\\]\\(([^)]+)\\)") { g in
            "<a href=\"\(g[1])\">\(g[0])</a>"
        }
        result = replacePattern(result, pattern: "\\*\\*([^*]+)\\*\\*") { g in "<strong>\(g[0])</strong>" }
        result = replacePattern(result, pattern: "__([^_]+)__") { g in "<strong>\(g[0])</strong>" }
        result = replacePattern(result, pattern: "\\*([^*]+)\\*") { g in "<em>\(g[0])</em>" }
        result = replacePattern(result, pattern: "_([^_]+)_") { g in "<em>\(g[0])</em>" }

        return result
    }

    private static func replacePattern(_ input: String, pattern: String, transform: ([String]) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let nsInput = input as NSString
        var result = ""
        var lastEnd = 0
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: nsInput.length))
        for match in matches {
            if match.range.location < lastEnd { continue }
            result += nsInput.substring(with: NSRange(location: lastEnd, length: match.range.location - lastEnd))
            var groups: [String] = []
            for i in 1..<match.numberOfRanges {
                let r = match.range(at: i)
                groups.append(r.location != NSNotFound ? nsInput.substring(with: r) : "")
            }
            result += transform(groups)
            lastEnd = match.range.location + match.range.length
        }
        result += nsInput.substring(from: lastEnd)
        return result
    }

    static func wrapHTML(title: String, body: String, theme: String = "auto") -> String {
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <title>\(escapeHTML(title))</title>
        <style>\(cssStyles)</style>
        <script>
        function setTheme(mode) {
            document.documentElement.classList.remove('dark');
            if (mode === 'dark' || (mode === 'auto' && window.matchMedia('(prefers-color-scheme: dark)').matches)) {
                document.documentElement.classList.add('dark');
            }
            window._themeMode = mode;
        }
        window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', function() {
            if (window._themeMode === 'auto') setTheme('auto');
        });
        setTheme('\(theme)');
        </script>
        </head>
        <body>
        <article>
        \(body)
        </article>
        </body>
        </html>
        """
    }

    private static let cssStyles = """
    :root { color-scheme: light dark; }
    body {
        font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif;
        line-height: 1.6;
        max-width: 800px;
        margin: 0 auto;
        padding: 32px 24px 64px;
        color: #1f2328;
        background: #ffffff;
    }
    html.dark body { color: #e6edf3; background: #0d1117; }
    html.dark code, html.dark pre { background: #161b22 !important; }
    html.dark blockquote { border-left-color: #30363d !important; color: #9198a1 !important; }
    html.dark hr { border-top-color: #30363d !important; }
    html.dark h1, html.dark h2 { border-bottom-color: #30363d !important; }
    html.dark a { color: #58a6ff !important; }
    h1, h2, h3, h4, h5, h6 { font-weight: 600; margin-top: 1.5em; margin-bottom: 0.5em; line-height: 1.25; }
    h1 { font-size: 2em; border-bottom: 1px solid #d0d7de; padding-bottom: 0.3em; }
    h2 { font-size: 1.5em; border-bottom: 1px solid #d0d7de; padding-bottom: 0.3em; }
    h3 { font-size: 1.25em; }
    p { margin: 0.8em 0; }
    code {
        font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
        background: #f6f8fa;
        padding: 0.2em 0.4em;
        border-radius: 4px;
        font-size: 0.9em;
    }
    pre { background: #f6f8fa; padding: 16px; border-radius: 8px; overflow-x: auto; }
    pre code { background: none; padding: 0; }
    blockquote { border-left: 4px solid #d0d7de; margin: 0.8em 0; padding: 0 1em; color: #59636e; }
    ul, ol { padding-left: 1.8em; margin: 0.8em 0; }
    li { margin: 0.3em 0; }
    a { color: #0969da; text-decoration: none; }
    a:hover { text-decoration: underline; }
    img { max-width: 100%; }
    hr { border: none; border-top: 1px solid #d0d7de; margin: 2em 0; }
    table { border-collapse: collapse; width: 100%; margin: 0.8em 0; }
    th, td { border: 1px solid #d0d7de; padding: 6px 13px; text-align: left; }
    th { font-weight: 600; background: #f6f8fa; }
    html.dark table th { background: #161b22; }
    html.dark table th, html.dark table td { border-color: #30363d; }
    """
}

// MARK: - Window controller (one per open file)

final class MarkdownWindowController: NSWindowController, NSWindowDelegate {
    private var webView: WKWebView!
    private var fileURL: URL
    private var fileMonitor: DispatchSourceFileSystemObject?

    init(fileURL: URL) {
        self.fileURL = fileURL
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        self.webView = webView

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = fileURL.lastPathComponent
        window.contentView = webView

        super.init(window: window)
        window.delegate = self

        loadFile()
        startMonitoring()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func loadFile() {
        guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else {
            let errorHTML = """
            <html><body style="font-family:-apple-system,sans-serif;padding:40px;">
            <h2>Could not read file</h2><p>\(fileURL.path)</p></body></html>
            """
            webView.loadHTMLString(errorHTML, baseURL: nil)
            return
        }
        let theme = UserDefaults.standard.string(forKey: "theme") ?? "auto"
        let body = MarkdownRenderer.render(content)
        let html = MarkdownRenderer.wrapHTML(title: fileURL.lastPathComponent, body: body, theme: theme)
        webView.loadHTMLString(html, baseURL: fileURL.deletingLastPathComponent())
        let zoom = UserDefaults.standard.double(forKey: "zoomLevel")
        webView.pageZoom = zoom > 0 ? zoom : 1.0
    }

    @objc func reload() {
        loadFile()
    }

    func applyTheme(_ theme: String) {
        webView.evaluateJavaScript("setTheme('\(theme)')") { _, _ in }
    }

    func zoomIn() {
        webView.pageZoom = min(webView.pageZoom + 0.1, 3.0)
        UserDefaults.standard.set(webView.pageZoom, forKey: "zoomLevel")
    }

    func zoomOut() {
        webView.pageZoom = max(webView.pageZoom - 0.1, 0.5)
        UserDefaults.standard.set(webView.pageZoom, forKey: "zoomLevel")
    }

    func resetZoom() {
        webView.pageZoom = 1.0
        UserDefaults.standard.set(1.0, forKey: "zoomLevel")
    }

    // Watches the file on disk and re-renders automatically on change.
    // Re-arms itself after every event so atomic-replace saves (write to
    // temp file, rename over original — common in many editors) are
    // still picked up even though the inode changes.
    private func startMonitoring() {
        stopMonitoring()
        let fd = Darwin.open(fileURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend],
            queue: DispatchQueue.main
        )
        source.setEventHandler { [weak self] in
            self?.loadFile()
            self?.startMonitoring()
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }
        fileMonitor = source
        source.resume()
    }

    private func stopMonitoring() {
        fileMonitor?.cancel()
        fileMonitor = nil
    }

    func windowWillClose(_ notification: Notification) {
        stopMonitoring()
    }
}

// MARK: - App delegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowControllers: [MarkdownWindowController] = []
    private var themeMenuItems: [String: NSMenuItem] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        setupMenu()

        // Support running directly from Terminal: ./MarkdownViewer file.md
        let args = CommandLine.arguments
        if args.count > 1 {
            openFile(at: URL(fileURLWithPath: args[1]))
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        return windowControllers.isEmpty
    }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        openPanel()
        return true
    }

    // Handles double-click, drag-and-drop, and "Open With" from Finder
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            openFile(at: url)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    private func openFile(at url: URL) {
        let controller = MarkdownWindowController(fileURL: url)
        windowControllers.append(controller)
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? UTType.plainText]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            openFile(at: url)
        }
    }

    @objc private func reloadFrontmost() {
        if let controller = NSApp.keyWindow?.windowController as? MarkdownWindowController {
            controller.reload()
        }
    }

    // MARK: Theme

    @objc private func setThemeAuto() { setTheme("auto") }
    @objc private func setThemeLight() { setTheme("light") }
    @objc private func setThemeDark() { setTheme("dark") }

    private func setTheme(_ theme: String) {
        UserDefaults.standard.set(theme, forKey: "theme")
        updateThemeMenuStates()
        for controller in windowControllers {
            controller.applyTheme(theme)
        }
    }

    private func updateThemeMenuStates() {
        let theme = UserDefaults.standard.string(forKey: "theme") ?? "auto"
        for (key, item) in themeMenuItems {
            item.state = key == theme ? .on : .off
        }
    }

    // MARK: Zoom

    @objc private func zoomIn() {
        (NSApp.keyWindow?.windowController as? MarkdownWindowController)?.zoomIn()
    }

    @objc private func zoomOut() {
        (NSApp.keyWindow?.windowController as? MarkdownWindowController)?.zoomOut()
    }

    @objc private func resetZoom() {
        (NSApp.keyWindow?.windowController as? MarkdownWindowController)?.resetZoom()
    }

    // MARK: Menu

    private func setupMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        appMenu.addItem(NSMenuItem(title: "Quit Glimpse", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenuItem.submenu = fileMenu

        let openItem = NSMenuItem(title: "Open…", action: #selector(openPanel), keyEquivalent: "o")
        openItem.target = self
        fileMenu.addItem(openItem)

        let reloadItem = NSMenuItem(title: "Reload", action: #selector(reloadFrontmost), keyEquivalent: "r")
        reloadItem.target = self
        fileMenu.addItem(reloadItem)

        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))

        // Edit menu
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))

        // View menu
        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "View")
        viewMenuItem.submenu = viewMenu

        let themeMenuItem = NSMenuItem(title: "Theme", action: nil, keyEquivalent: "")
        let themeMenu = NSMenu(title: "Theme")
        themeMenuItem.submenu = themeMenu

        let autoItem = NSMenuItem(title: "System", action: #selector(setThemeAuto), keyEquivalent: "")
        autoItem.target = self
        let lightItem = NSMenuItem(title: "Light", action: #selector(setThemeLight), keyEquivalent: "")
        lightItem.target = self
        let darkItem = NSMenuItem(title: "Dark", action: #selector(setThemeDark), keyEquivalent: "")
        darkItem.target = self

        themeMenu.addItem(autoItem)
        themeMenu.addItem(lightItem)
        themeMenu.addItem(darkItem)

        themeMenuItems = ["auto": autoItem, "light": lightItem, "dark": darkItem]
        updateThemeMenuStates()

        viewMenu.addItem(themeMenuItem)
        viewMenu.addItem(NSMenuItem.separator())

        let zoomInItem = NSMenuItem(title: "Zoom In", action: #selector(zoomIn), keyEquivalent: "+")
        zoomInItem.target = self
        viewMenu.addItem(zoomInItem)

        let zoomOutItem = NSMenuItem(title: "Zoom Out", action: #selector(zoomOut), keyEquivalent: "-")
        zoomOutItem.target = self
        viewMenu.addItem(zoomOutItem)

        let resetZoomItem = NSMenuItem(title: "Actual Size", action: #selector(resetZoom), keyEquivalent: "0")
        resetZoomItem.target = self
        viewMenu.addItem(resetZoomItem)

        NSApp.mainMenu = mainMenu
    }
}

// MARK: - Entry point

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
