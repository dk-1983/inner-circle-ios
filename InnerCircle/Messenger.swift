import SwiftUI
import WebKit

@MainActor
final class ContactLinks {
    static let shared = ContactLinks()
    private weak var view: WKWebView?
    private var pending: String?

    nonisolated static func valid(_ value: String) -> Bool {
        value.utf8.count <= 350 && value.range(of: #"^innercircle://[a-z0-9.-]+(:[0-9]{1,5})?/contact/[a-z0-9][a-z0-9_.-]{2,31}\z"#, options: .regularExpression) != nil
    }

    func receive(_ url: URL) {
        guard Self.valid(url.absoluteString) else { return }
        pending = url.absoluteString
        deliver()
    }

    func ready(_ web: WKWebView) {
        view = web
        deliver()
    }

    func detach(_ web: WKWebView) {
        if view === web { view = nil }
    }

    private func deliver() {
        guard let link = pending, let web = view, let url = web.url,
              url.scheme == "https", let host = url.host else { return }
        pending = nil
        let authority = host + (url.port.map { ":\($0)" } ?? "")
        guard link.hasPrefix("innercircle://\(authority)/contact/") else { return }
        web.callAsyncJavaScript("return window.innerContactLink?.(link)", arguments: ["link": link],
                                in: nil, in: .page, completionHandler: nil)
    }
}

struct Messenger: UIViewControllerRepresentable {
    let connection: Connection
    let ru: Bool
    let onRecovery: (String?) -> Void

    func makeUIViewController(context: Context) -> MessengerController {
        let controller = MessengerController()
        controller.server = connection.server
        controller.ru = ru
        if connection.recovery { controller.onRecovery = onRecovery }
        controller.open(connection)
        return controller
    }

    func updateUIViewController(_ controller: MessengerController, context: Context) {}

    static func dismantleUIViewController(_ controller: MessengerController, coordinator: ()) {
        ContactLinks.shared.detach(controller.web)
        controller.pip.reset()
        Alerts.shared.closeAudio(controller.web)
        controller.web.stopLoading()
        controller.web.configuration.userContentController.removeAllUserScripts()
        controller.web.closeAllMediaPresentations()
        controller.web.loadHTMLString("", baseURL: nil)
    }
}

final class MessengerController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    var onRecovery: ((String?) -> Void)?
    private var startURL: URL {
        let root = server.url.appending(path: "/")
        return onRecovery == nil ? root : root.appending(queryItems: [URLQueryItem(name: "recover", value: "native")])
    }
    var server: Server!
    var ru = false
    let pip = CallPip()
    lazy var web: WKWebView = {
        let config = WKWebViewConfiguration()
        if onRecovery == nil {
            config.userContentController.add(pip, name: "innerPip")
            config.applicationNameForUserAgent = "InnerCircleCards/1"
            config.userContentController.addScriptMessageHandler(Alerts.shared, contentWorld: .page, name: "innerAlerts")
            config.userContentController.addScriptMessageHandler(MobileProof(server: server), contentWorld: .page, name: "innerMobile")
        }
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: config)
        pip.bind(view)
        view.uiDelegate = self
        view.navigationDelegate = self
        view.scrollView.contentInsetAdjustmentBehavior = .never
        return view
    }()

    override func loadView() { view = web }

    func open(_ connection: Connection) {
        if !connection.recovery { Alerts.shared.open(connection, web) }
        let language = ["ru", "en"].contains(connection.language) ? connection.language : ""
        // Only the validated hex token is inserted, once, before the server client reads sessionStorage.
        let credentials = connection.token.map { "sessionStorage.setItem('inner-circle-session','\($0)');" } ?? ""
        let origin = String(decoding: try! JSONEncoder().encode(connection.server.url.absoluteString), as: UTF8.self)
        let source = """
        if (location.origin === \(origin) && location.pathname === '/') {
          \(credentials)
          if ('\(language)') localStorage.setItem('inner-circle-language','\(language)');
          else localStorage.removeItem('inner-circle-language');
        }
        """
        web.configuration.userContentController.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web.load(URLRequest(url: startURL))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.configuration.userContentController.removeAllUserScripts()
        if onRecovery == nil, let url = webView.url, server.allows(url) {
            ContactLinks.shared.ready(webView)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, action.targetFrame?.isMainFrame == true,
              server.allows(url) else { decisionHandler(.cancel); return }
        if let callback = onRecovery, url.path == "/", url.query == "recovered" || url.query == "recovery-closed" {
            decisionHandler(.cancel)
            onRecovery = nil
            let user = url.query == "recovered" ? url.fragment : nil
            let valid = user?.range(of: "^[a-z0-9][a-z0-9_.-]{2,31}$", options: .regularExpression) != nil
            DispatchQueue.main.async { callback(valid ? user : nil) }
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let allowed = frame.isMainFrame && origin.protocol == "https" &&
            origin.host.lowercased() == server.url.host &&
            (origin.port == 0 ? 443 : origin.port) == (server.url.port ?? 443)
        if allowed && Alerts.shared.takeMicrophoneGrant(webView, type) { decisionHandler(.grant); return }
        decisionHandler(allowed ? .prompt : .deny)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard frame.isMainFrame, presentedViewController == nil, view.window != nil else {
            completionHandler(false)
            return
        }
        let dialog = UIAlertController(title: server.url.host, message: message, preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: ru ? "Отмена" : "Cancel", style: .cancel) { _ in completionHandler(false) })
        dialog.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(dialog, animated: true)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled, presentedViewController == nil else { return }
        let dialog = UIAlertController(title: server.url.host, message: ru ? "Не удалось открыть сервер." : "Server unavailable.", preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: ru ? "Повторить" : "Retry", style: .default) { [weak self] _ in
            guard let self else { return }
            self.web.load(URLRequest(url: self.startURL))
        })
        dialog.addAction(UIAlertAction(title: ru ? "Закрыть" : "Close", style: .cancel))
        present(dialog, animated: true)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        pip.reset()
        Alerts.shared.closeAudio(webView)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pip.reset()
        Alerts.shared.closeAudio(webView)
        webView.reload()
    }
}
