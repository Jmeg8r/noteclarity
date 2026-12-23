import AppKit
import WebKit
import Darwin
// usage: rtc <none|script|lockdown|spi>   Loopback only.
setvbuf(stdout, nil, _IONBF, 0)
let mode = CommandLine.arguments[1]
func listener(_ type: Int32, _ label: String) -> Int {
    let s = socket(AF_INET, type, 0)
    var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
    var l = socklen_t(MemoryLayout<sockaddr_in>.size)
    withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = bind(s, $0, l); _ = getsockname(s, $0, &l) } }
    if type == SOCK_STREAM { listen(s, 16) }
    Thread.detachNewThread {
        var buf = [UInt8](repeating: 0, count: 2048), n = 0
        while true {
            if type == SOCK_STREAM { let c = accept(s, nil, nil); if c >= 0 { n += 1; print("LEAK \(label): TCP connection #\(n)"); close(c) } }
            else { let r = recv(s, &buf, 2048, 0); if r > 0 { n += 1; if n <= 2 { print("LEAK \(label): \(r) bytes") } } }
        }
    }
    return Int(UInt16(bigEndian: a.sin_port))
}
let uMain = listener(SOCK_DGRAM, "webrtc-main"), uFrame = listener(SOCK_DGRAM, "webrtc-iframe-sync"), uLate = listener(SOCK_DGRAM, "webrtc-iframe-late"), uSrc = listener(SOCK_DGRAM, "webrtc-srcdoc")
let uWT = listener(SOCK_DGRAM, "webtransport")
let uWk = listener(SOCK_DGRAM, "webtransport-worker")
let tPre = listener(SOCK_STREAM, "preconnect"), tFetch = listener(SOCK_STREAM, "fetch"), tCtl = listener(SOCK_STREAM, "CONTROL")
do { let c = socket(AF_INET, SOCK_STREAM, 0); var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1"); a.sin_port = UInt16(tCtl).bigEndian
  withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = connect(c, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } } }
final class H: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    var ok = false
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { print("PAGE", m.body) }
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if !ok, a.navigationType == .other, a.targetFrame?.isMainFrame == true { ok = true; decisionHandler(.allow) } else { print("nav refused", a.request.url?.absoluteString ?? ""); decisionHandler(.cancel) }
    }
}
let html = """
<link rel="dns-prefetch" href="//nc-probe-\(mode).invalid"><link rel="preconnect" href="http://127.0.0.1:\(tPre)">
<body><script>
const log = m => webkit.messageHandlers.probe.postMessage(String(m));
window.rtc = (w, port, name) => { try { const C = w.RTCPeerConnection || w.webkitRTCPeerConnection; if (!C) return log(name + ': no constructor');
  const pc = new C({iceServers:[{urls:'stun:127.0.0.1:' + port}]}); pc.createDataChannel('x'); pc.createOffer().then(o => pc.setLocalDescription(o)).catch(e => log(name + ' ' + e)); (window.keep = window.keep || []).push(pc); log(name + ': constructed'); } catch (e) { log(name + ' threw ' + e); } };
rtc(window, \(uMain), 'main');
const f = document.createElement('iframe'); document.body.appendChild(f); rtc(f.contentWindow, \(uFrame), 'iframe-sync');
setTimeout(() => rtc(f.contentWindow, \(uLate), 'iframe-late'), 500);
const g = document.createElement('iframe'); g.srcdoc = '<script>parent.rtc(window, \(uSrc), "srcdoc")<\\/script>'; document.body.appendChild(g);
log('WebTransport ' + typeof WebTransport);
try { new WebTransport('https://127.0.0.1:\(uWT)/x').ready.catch(e => log('wt ' + e)); } catch (e) { log('wt threw ' + e); }
try { const b = URL.createObjectURL(new Blob(["postMessage('worker alive, WT ' + typeof WebTransport + ' RTC ' + typeof RTCPeerConnection); try { new WebTransport('https://127.0.0.1:\(uWk)/x').ready.catch(e => postMessage('w ' + e)); } catch (e) { postMessage('w threw ' + e); }"])); const w = new Worker(b); w.onmessage = m => log(m.data); w.onerror = e => log('worker error ' + e.message); } catch (e) { log('worker threw ' + e); }
fetch('http://127.0.0.1:\(tFetch)/').catch(e => log('fetch ' + e));
</script></body>
"""
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let h = H(), cfg = WKWebViewConfiguration(); cfg.websiteDataStore = .nonPersistent()
cfg.userContentController.add(h, name: "probe")
if mode == "script" {
    cfg.userContentController.addUserScript(WKUserScript(source: "for (const k of ['RTCPeerConnection','webkitRTCPeerConnection','RTCDataChannel','WebTransport']) { delete window[k]; }", injectionTime: .atDocumentStart, forMainFrameOnly: false))
}
if mode == "lockdown" { cfg.defaultWebpagePreferences.isLockdownModeEnabled = true }
if mode == "spi" { let sel = NSSelectorFromString("_setPeerConnectionEnabled:"); print("SPI available:", cfg.preferences.responds(to: sel)); if cfg.preferences.responds(to: sel) { cfg.preferences.setValue(false, forKey: "peerConnectionEnabled") } }
let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 300, height: 200), configuration: cfg); wv.navigationDelegate = h
let rules = #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},{"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}}]"#
WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "p", encodedContentRuleList: rules) { l, _ in DispatchQueue.main.async {
    wv.configuration.userContentController.add(l!); wv.loadHTMLString(html, baseURL: URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)) } }
DispatchQueue.main.asyncAfter(deadline: .now() + 6) { exit(0) }
app.run()
