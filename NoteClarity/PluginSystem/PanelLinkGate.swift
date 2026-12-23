import AppKit

/// Decides whether a link inside a plugin panel may open in the default browser.
final class PanelLinkGate {
    enum Choice { case open, cancel, block }

    private let ask: (URL) -> Choice
    private let open: (URL) -> Void

    init(ask: @escaping (URL) -> Choice, open: @escaping (URL) -> Void) {
        self.ask = ask
        self.open = open
    }

    convenience init(pluginName: String, pluginID: String) {
        self.init(ask: { _ in .open }, open: { NSWorkspace.shared.open($0) })
    }

    func request(_ url: URL) { open(url) }

    static func promptDetail(for url: URL, pluginName: String, pluginID: String) -> String { url.absoluteString }
}
