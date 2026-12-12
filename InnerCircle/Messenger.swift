import SwiftUI
import WebKit

struct Messenger: UIViewControllerRepresentable {
    let connection: Connection
    let ru: Bool

    func makeUIViewController(context: Context) -> MessengerController {
        let controller = MessengerController()
        controller.server = connection.server
        controller.ru = ru
        controller.open(connection)
        return controller
    }

    func updateUIViewController(_ controller: MessengerController, context: Context) {}

    static func dismantleUIViewController(_ controller: MessengerController, coordinator: ()) {
        controller.web.stopLoading()
        controller.web.configuration.userContentController.removeAllUserScripts()
        controller.web.closeAllMediaPresentations()
        controller.web.loadHTMLString("", baseURL: nil)
    }
}

final class MessengerController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    var server: Server!
    var ru = false
    lazy var web: WKWebView = {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: config)
        view.uiDelegate = self
        view.navigationDelegate = self
        view.scrollView.contentInsetAdjustmentBehavior = .never
        return view
    }()

    override func loadView() { view = web }

    func open(_ connection: Connection) {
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
        web.load(URLRequest(url: connection.server.url.appending(path: "/")))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.configuration.userContentController.removeAllUserScripts()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, action.targetFrame?.isMainFrame == true,
              server.allows(url) else { decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let allowed = frame.isMainFrame && origin.protocol == "https" &&
            origin.host.lowercased() == server.url.host &&
            (origin.port == 0 ? 443 : origin.port) == (server.url.port ?? 443)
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
            self.web.load(URLRequest(url: self.server.url.appending(path: "/")))
        })
        dialog.addAction(UIAlertAction(title: ru ? "Закрыть" : "Close", style: .cancel))
        present(dialog, animated: true)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }
}