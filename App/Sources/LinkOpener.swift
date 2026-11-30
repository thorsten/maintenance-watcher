import AppKit

/// Hands a link to the system. The model decides with `LinkPolicy` whether a link may get here at all.
@MainActor
protocol LinkOpening {
    func open(_ url: URL)
    func copy(_ url: URL)
}

struct SystemLinkOpener: LinkOpening {
    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func copy(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }
}

/// Does nothing: previews and tests that do not care.
struct NoLinkOpener: LinkOpening {
    func open(_ url: URL) {}
    func copy(_ url: URL) {}
}
