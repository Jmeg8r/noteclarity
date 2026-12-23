import XCTest
import WebKit
@testable import NoteClarity

/// Drives real panel web views: `ui.panel` alone must not move data out of the app.
final class PanelIsolationTests: XCTestCase {
    private static let loadTimeout: TimeInterval = 15
    private var panels: [PanelController] = []

    override func tearDown() {
        for panel in panels { panel.teardown() }
        panels = []
    }

    private func panel(html: String, baseURL: URL = FileManager.default.temporaryDirectory,
                       networkAllowed: Bool = false, gate: PanelLinkGate) -> PanelController {
        let panel = PanelController(pluginID: "nc.fixture", panelID: UUID().uuidString, title: "Fixture",
                                    location: .right, html: html, baseURL: baseURL, instance: nil,
                                    networkAllowed: networkAllowed, linkGate: gate)
        panels.append(panel)
        return panel
    }

    private func refusingGate() -> PanelLinkGate { PanelLinkGate(ask: { _ in .cancel }, open: { _ in }) }

    /// Polls a page expression until it is a non-empty string.
    private func value(of expression: String, in panel: PanelController) throws -> String {
        var result: String?
        let deadline = Date().addingTimeInterval(Self.loadTimeout)
        while result == nil, Date() < deadline {
            let polled = expectation(description: "evaluated \(expression)")
            panel.webView.evaluateJavaScript(expression) { value, _ in
                if let text = value as? String, !text.isEmpty { result = text }
                polled.fulfill()
            }
            wait(for: [polled], timeout: Self.loadTimeout)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        return try XCTUnwrap(result, "page never produced a value for \(expression)")
    }

    private static let channelReport = """
    <body><script>
    const names = w => ['RTCPeerConnection', 'webkitRTCPeerConnection', 'WebTransport'].filter(n => typeof w[n] !== 'undefined');
    const frame = document.createElement('iframe'); document.body.appendChild(frame);
    const found = { page: names(window), frame: names(frame.contentWindow) };
    const source = "postMessage(['RTCPeerConnection', 'WebTransport'].filter(n => typeof self[n] !== 'undefined'))";
    const worker = new Worker(URL.createObjectURL(new Blob([source])));
    worker.onmessage = m => { found.worker = m.data; window.report = JSON.stringify(found); };
    </script></body>
    """

    func testPanelWithoutNetworkHasNoWebRTCOrWebTransportInPageFrameOrWorker() throws {
        let report = try value(of: "window.report || ''", in: panel(html: Self.channelReport, gate: refusingGate()))
        XCTAssertEqual(report, #"{"page":[],"frame":[],"worker":[]}"#)
    }

    /// Control: the same report finds the API when the plugin holds `network`.
    func testPanelWithNetworkStillHasWebRTC() throws {
        let report = try value(of: "window.report || ''",
                               in: panel(html: Self.channelReport, networkAllowed: true, gate: refusingGate()))
        XCTAssertTrue(report.contains("RTCPeerConnection"), report)
    }

    private func scriptedClick(clicks: Int = 1, answer: PanelLinkGate.Choice) -> (asked: [URL], opened: [URL]) {
        var asked: [URL] = [], opened: [URL] = []
        let first = expectation(description: "gate reached")
        first.assertForOverFulfill = false
        let gate = PanelLinkGate(ask: { asked.append($0); first.fulfill(); return answer },
                                 open: { opened.append($0); first.fulfill() })
        _ = panel(html: """
        <a id="a" href="https://example.invalid/?doc=text">x</a>
        <script>for (let i = 0; i < \(clicks); i++) setTimeout(() => document.getElementById('a').click(), 200 * (i + 1));</script>
        """, gate: gate)
        wait(for: [first], timeout: Self.loadTimeout)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2 * Double(clicks) + 0.5))
        return (asked, opened)
    }

    func testScriptedLinkClickOpensNothingWithoutConfirmation() {
        let result = scriptedClick(answer: .cancel)
        XCTAssertEqual(result.opened, [])
        XCTAssertEqual(result.asked.map(\.absoluteString), ["https://example.invalid/?doc=text"])
    }

    func testConfirmedLinkOpensOnce() {
        let result = scriptedClick(answer: .open)
        XCTAssertEqual(result.opened.map(\.absoluteString), ["https://example.invalid/?doc=text"])
    }

    func testBlockAnswerStopsFurtherPrompts() {
        let result = scriptedClick(clicks: 3, answer: .block)
        XCTAssertEqual(result.asked.count, 1)
        XCTAssertEqual(result.opened, [])
    }

    func testRequestDuringAPromptIsDropped() {
        var asked = 0
        var gate: PanelLinkGate!
        gate = PanelLinkGate(ask: { url in
            asked += 1
            if asked < 3 { gate.request(url) }
            return .cancel
        }, open: { _ in })
        gate.request(URL(string: "https://example.invalid/")!)
        XCTAssertEqual(asked, 1)
    }

    func testPromptShowsRealHostAndBoundsTheURL() {
        let long = "https://trusted.example@evil.invalid/?d=" + String(repeating: "a", count: 5_000)
        let text = PanelLinkGate.promptDetail(for: URL(string: long)!, pluginName: "Fixture", pluginID: "nc.fixture")
        XCTAssertTrue(text.contains("Site: evil.invalid"), text)
        XCTAssertTrue(text.contains("nc.fixture"), text)
        XCTAssertTrue(text.contains("\(long.count) characters"), text)
        XCTAssertLessThan(text.count, 1_000)
    }

    func testReturnKeyInThePromptMeansCancel() {
        let alert = PanelLinkGate.makeAlert(for: URL(string: "https://example.invalid/")!,
                                            pluginName: "Fixture", pluginID: "nc.fixture")
        alert.layout()
        XCTAssertEqual(alert.buttons.map(\.title), ["Cancel", "Open Link", "Block Links From This Plugin"])
        XCTAssertEqual(alert.buttons.filter { $0.keyEquivalent == "\r" }.map(\.title), ["Cancel"])
    }

    /// The shipped preview must still render with the lockdown applied.
    func testBundledMarkdownPanelRendersWithoutNetwork() throws {
        let directory = try XCTUnwrap(Bundle.main.resourceURL)
            .appendingPathComponent("BundledPlugins/com.example.markdownpreview")
        let html = try String(contentsOf: directory.appendingPathComponent("panel.html"), encoding: .utf8)
        let preview = panel(html: html, baseURL: directory, gate: refusingGate())
        preview.postToWebview(["type": "render", "html": "<h1>Hello</h1>"])
        XCTAssertEqual(try value(of: "document.getElementById('content')?.innerHTML || ''", in: preview), "<h1>Hello</h1>")
    }
}
