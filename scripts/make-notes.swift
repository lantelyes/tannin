// Turns CHANGELOG.md into the pages and text that describe a release, so the notes are written once.
//
//   swift scripts/make-notes.swift site                     docs/whats-new.html, and docs/notes/<version>.html
//                                                           (what the update window shows) for each release
//   swift scripts/make-notes.swift text <version>           the text for the GitHub release, on standard output
//   swift scripts/make-notes.swift check <version>          fails unless the changelog has notes for that version
//   swift scripts/make-notes.swift stamp <version> <date>   writes the release date into that version's heading
//
// Options, for trying things without touching the real files: --changelog <file>  --docs <folder>
// A version whose heading says "(not released yet)" is left out of the site until it has been stamped.
import Foundation

// MARK: Reading the changelog

struct Release {
    enum Block {
        case heading(String)
        case list([String])
        case paragraph(String)
    }

    let version: String
    /// The date as written in the heading, or nil while the version is not released.
    let date: String?
    /// The section as written, for places that take Markdown.
    var markdown: [String] = []
    var blocks: [Block] = []
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("make-notes: \(message)\n".utf8))
    exit(1)
}

func parse(_ changelog: String) -> [Release] {
    var releases: [Release] = []
    var items: [String]?
    var paragraph: String?

    func close() {
        guard !releases.isEmpty else { return }
        if let list = items { releases[releases.count - 1].blocks.append(.list(list)) }
        if let text = paragraph { releases[releases.count - 1].blocks.append(.paragraph(text)) }
        items = nil
        paragraph = nil
    }

    for line in changelog.components(separatedBy: "\n") {
        if let match = line.wholeMatch(of: #/## (\d+\.\d+\.\d+)(?: \((.+)\))?/#) {
            close()
            let date = match.2.map(String.init)
            releases.append(Release(version: String(match.1), date: date == "not released yet" ? nil : date))
            continue
        }
        guard !releases.isEmpty else { continue }
        releases[releases.count - 1].markdown.append(line)
        let text = line.trimmingCharacters(in: .whitespaces)
        if text.isEmpty {
            close()
        } else if text.hasPrefix("### ") {
            close()
            releases[releases.count - 1].blocks.append(.heading(String(text.dropFirst(4))))
        } else if text.hasPrefix("- ") {
            if paragraph != nil { close() }
            items = (items ?? []) + [String(text.dropFirst(2))]
        } else if let list = items, let last = list.last {
            // A wrapped line belongs to the item above it.
            items = list.dropLast() + ["\(last) \(text)"]
        } else {
            paragraph = paragraph.map { "\($0) \(text)" } ?? text
        }
    }
    close()
    for index in releases.indices {
        releases[index].markdown = Array(releases[index].markdown.trimmingPrefix { $0.isEmpty })
        while releases[index].markdown.last?.isEmpty == true { releases[index].markdown.removeLast() }
    }
    return releases
}

// MARK: Writing HTML

/// One line of changelog text as HTML: escaped, with the little Markdown the changelog uses.
func html(_ text: String) -> String {
    var out = text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
    // Quotation marks first, while the only ones in the text are the changelog's own.
    out = out.replacing(#/"([^"]+)"/#) { "“\($0.1)”" }
    out = out.replacing(#/\*\*(.+?)\*\*/#) { "<strong>\($0.1)</strong>" }
    out = out.replacing(#/`(.+?)`/#) { "<code>\($0.1)</code>" }
    out = out.replacing(#/\[(.+?)\]\((https?:[^)\s]+)\)/#) { "<a href=\"\($0.2)\">\($0.1)</a>" }
    out = out.replacing(#/(\w)'/#) { "\($0.1)’" }
    return out
}

func body(of release: Release, heading tag: String) -> String {
    release.blocks.map { block in
        switch block {
        case let .heading(text): "<\(tag)>\(html(text))</\(tag)>"
        case let .paragraph(text): "<p>\(html(text))</p>"
        case let .list(items): "<ul>\n" + items.map { "  <li>\(html($0))</li>" }.joined(separator: "\n") + "\n</ul>"
        }
    }.joined(separator: "\n")
}

func whatsNewPage(_ releases: [Release]) -> String {
    let arrow = #"<svg aria-hidden="true" viewBox="0 0 16 16" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"><path d="M3 13 13 3M4 3h9v9"/></svg>"#
    let versions = releases.map { release in
        """
              <a href="#release-\(release.version)"><strong>\(release.version)</strong><span>\(html(release.date ?? ""))</span></a>
        """
    }.joined(separator: "\n")
    let sections = releases.enumerated().map { index, release in
        let version = release.version
        let latest = index == 0 ? "<span>Latest</span>" : ""
        return """
          <section class="release" aria-labelledby="v\(version)" id="release-\(version)">
            <div class="version">
              <h2 id="v\(version)"><a href="#release-\(version)">\(version)</a>\(latest)</h2>
              <span class="date">\(html(release.date ?? ""))</span>
              <a class="versionlink" href="https://github.com/lantelyes/tannin/releases/tag/v\(version)" aria-label="Tannin \(version) release on GitHub">View on GitHub \(arrow)</a>
            </div>
            <div class="changes">
        \(body(of: release, heading: "h3"))
            </div>
          </section>
        """
    }.joined(separator: "\n")
    return """
    <!doctype html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <meta name="color-scheme" content="light dark">
      <title>What’s new in Tannin</title>
      <meta name="description" content="Release notes for every version of Tannin for Mac.">
      <link rel="icon" href="icon.png">
      <link rel="stylesheet" href="vista.css">
    </head>
    <body class="news">
    <!-- Written by scripts/make-notes.swift from CHANGELOG.md. Change the notes there, not here. -->

    <header class="hero" id="top">
      <nav class="wrap" aria-label="Primary">
        <a class="brand" href="index.html"><img src="icon.png" alt="">Tannin</a>
        <div class="links">
          <a href="index.html#install">How to install</a>
          <a href="#top" aria-current="page">What’s new</a>
          <a href="https://github.com/lantelyes/tannin">GitHub \(arrow)</a>
        </div>
      </nav>
      <h1>What’s new</h1>
      <details class="jump">
        <summary>Jump to version
          <svg aria-hidden="true" width="14" height="14" viewBox="0 0 16 16"><path d="m3 6 5 5 5-5" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"/></svg>
        </summary>
        <div class="options">
    \(versions)
        </div>
      </details>
    </header>
    <main>
    \(sections)
      <a href="#top" class="top">Back to top ↑</a>
    </main>
    <footer class="wrap">
      <div class="foot">
        <a class="brand" href="index.html"><img src="icon.png" alt="">Tannin</a>
        <div class="links">
          <a href="https://github.com/lantelyes/tannin">Source code</a>
          <a href="https://github.com/lantelyes/tannin/issues">Report an issue</a>
          <a href="https://github.com/lantelyes/tannin/blob/main/LICENSE">GPL-3.0</a>
        </div>
      </div>
      <p class="legal">Tannin is independent of Valve, Apple and CodeWeavers. Steam is a trademark of Valve Corporation. Game artwork belongs to its publishers.</p>
    </footer>
    <script>
      const picker = document.querySelector('.jump');
      document.addEventListener('click', event => {
        if (!picker.contains(event.target) || event.target.closest('.options a')) picker.open = false;
      });
      picker.addEventListener('keydown', event => {
        if (event.key === 'Escape') {
          picker.open = false;
          picker.querySelector('summary').focus();
        }
      });
      picker.addEventListener('focusout', event => {
        if (event.relatedTarget && !picker.contains(event.relatedTarget)) picker.open = false;
      });
    </script>
    </body>
    </html>

    """
}

/// The notes as the update window shows them: small, no navigation, in the Mac's own typeface and colours,
/// with nothing loaded from anywhere else. The newest version comes first, then the ones before it.
func notesPage(_ releases: [Release]) -> String {
let version = releases.first?.version ?? ""
    // Keep previously published Sparkle pages byte-for-byte reproducible from the same changelog.
    let useDusk = version.compare("0.11.0", options: .numeric) == .orderedDescending
    let styles = useDusk ? """
    :root { color-scheme: light dark; --accent: #b31c41; }
    @media (prefers-color-scheme: dark) { :root { --accent: #ff958e; } }
    body { margin: 0; padding: 11px 14px; font: 12.5px/16.5px -apple-system, BlinkMacSystemFont, sans-serif; color: CanvasText; }
    h2 { margin: 17px 0 7px; padding-top: 14px; border-top: 1px solid #8884; font-size: 15px; line-height: 1.28; }
    h2:first-child { margin-top: 0; border: 0; padding-top: 0; }
    h3 { margin: 10px 0 3px; font-size: 13px; }
    ul { margin: 0 0 8px; padding-left: 17px; }
    li { margin: 4px 0; padding-left: 2px; }
    li::marker, a { color: var(--accent); }
    strong { font-weight: 620; }
    p { margin: 6px 0; }
    """ : """
    :root { color-scheme: light dark; }
    body { margin: 0; padding: 10px 14px; font: 12px/17px -apple-system, BlinkMacSystemFont, sans-serif; color: CanvasText; }
    h2 { margin: 0 0 4px; font-size: 13px; line-height: 17px; font-weight: 700; }
    h3 { margin: 0 0 2px; font-size: 12px; font-weight: 600; }
    ul { margin: 0 0 10px; padding-left: 18px; }
    p { margin: 0 0 10px; }
    a { color: LinkText; }
    """
    let sections = releases.map { "<h2>New in \($0.version)</h2>\n\(body(of: $0, heading: "h3"))" }.joined(separator: "\n")
    return """
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="color-scheme" content="light dark">
    <title>What’s new in Tannin \(releases.first?.version ?? "")</title>
    <style>
    \(styles)
    </style>
    </head>
    <body>
    <!-- Written by scripts/make-notes.swift from CHANGELOG.md. Change the notes there, not here. -->
    \(sections)
    </body>
    </html>

    """
}

// MARK: Commands

var arguments = Array(CommandLine.arguments.dropFirst())

func option(_ name: String, default fallback: String) -> String {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return fallback }
    let value = arguments[index + 1]
    arguments.removeSubrange(index...index + 1)
    return value
}

let changelogFile = URL(fileURLWithPath: option("--changelog", default: "CHANGELOG.md"))
let docs = URL(fileURLWithPath: option("--docs", default: "docs"))

guard let changelog = try? String(contentsOf: changelogFile, encoding: .utf8) else {
    fail("cannot read \(changelogFile.path)")
}
let releases = parse(changelog)

func release(_ version: String) -> Release {
    guard let found = releases.first(where: { $0.version == version }) else {
        fail("\(changelogFile.lastPathComponent) has no section headed \"## \(version)\"")
    }
    guard !found.blocks.isEmpty else { fail("the section for \(version) is empty") }
    return found
}

func write(_ text: String, to file: URL) {
    do {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
        print("wrote \(file.path)")
    } catch {
        fail("cannot write \(file.path): \(error.localizedDescription)")
    }
}

switch arguments.first {
case "site" where arguments.count == 1:
    let released = releases.filter { $0.date != nil }
    guard !released.isEmpty else { fail("no released version in \(changelogFile.lastPathComponent)") }
    write(whatsNewPage(released), to: docs.appending(path: "whats-new.html"))
    for (index, release) in released.enumerated() {
        write(notesPage(Array(released[index...])), to: docs.appending(path: "notes/\(release.version).html"))
    }

case "text" where arguments.count == 2:
    let version = arguments[1]
    print(release(version).markdown.joined(separator: "\n"))
    print("""

    To install, download `Tannin-\(version).zip` below, unzip it, and drag Tannin to your Applications folder. \
    The first time you open it, macOS blocks it because the app isn't notarized. Go to \
    System Settings > Privacy & Security and click Open Anyway. \
    The [README](https://github.com/lantelyes/tannin#install) has every step. If you already have Tannin 0.2.0 \
    or later, choose Tannin > Check for Updates instead.

    Requires Apple silicon and macOS 26 or later. This is an early test build.
    """)

case "check" where arguments.count == 2:
    _ = release(arguments[1])

case "stamp" where arguments.count == 3:
    let (version, date) = (arguments[1], arguments[2])
    let found = release(version)
    if let existing = found.date {
        print("\(version) is already dated \(existing)")
    } else {
        var lines = changelog.components(separatedBy: "\n")
        guard let index = lines.firstIndex(where: { $0.hasPrefix("## \(version)") }) else { fail("lost the heading for \(version)") }
        lines[index] = "## \(version) (\(date))"
        write(lines.joined(separator: "\n"), to: changelogFile)
    }

default:
    fail("usage: make-notes.swift site | text <version> | check <version> | stamp <version> <date>  [--changelog <file>] [--docs <folder>]")
}
