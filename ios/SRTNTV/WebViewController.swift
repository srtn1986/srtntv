// ui/ klasorundeki HTML arayuzu gosterir ve window.pywebview.api cagrilarini Backend'e baglar.
import UIKit
import WebKit

final class WebViewController: UIViewController, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    private var web: WKWebView!
    private lazy var backend = Backend(store: DeviceConfigStore(), onPlay: { [weak self] item in
        await self?.present(item)
    })

    /// Mac'teki pywebview koprusunun aynisi: api.<metot>(...) bir Promise dondurur.
    private static let bridge = """
    document.documentElement.classList.add('ios');
    window.pywebview = {api: new Proxy({}, {get: (_, method) => (...args) =>
      window.webkit.messageHandlers.api.postMessage({method, args: args.map(a => a === undefined ? null : a)}).then(JSON.parse)})};
    """

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func loadView() {
        let cfg = WKWebViewConfiguration()
        cfg.userContentController.addUserScript(WKUserScript(source: Self.bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        cfg.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "api")
        web = WKWebView(frame: .zero, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = .base
        web.scrollView.backgroundColor = .base
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.isScrollEnabled = false      // kaydirma sayfanin icindeki listelerde
        web.navigationDelegate = self
        #if DEBUG
        web.isInspectable = true
        #endif
        view = web
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        loadUI()
    }

    private func loadUI() {
        let ui = Bundle.main.bundleURL.appendingPathComponent("ui", isDirectory: true)
        web.loadFileURL(ui.appendingPathComponent("index.html"), allowingReadAccessTo: ui)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any],
              let method = body["method"] as? String else { return replyHandler(nil, "Geçersiz çağrı") }
        let args = body["args"] as? [Any] ?? []
        Task {
            do { replyHandler(try await backend.call(method, args), nil) }
            catch { replyHandler(nil, error.localizedDescription) }
        }
    }

    // Arayuz yalnizca paketteki dosyalardan acilir
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.isFileURL == true ? .allow : .cancel)
    }

    // iOS bellek icin web surecini kapatirsa bos ekran kalmasin
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loadUI() }

    private func present(_ item: PlayItem) {
        guard presentedViewController == nil else { return }
        view.endEditing(true)
        let p = PlayerViewController(item: item)
        p.modalPresentationStyle = .fullScreen
        p.modalTransitionStyle = .crossDissolve
        present(p, animated: true)
    }
}
