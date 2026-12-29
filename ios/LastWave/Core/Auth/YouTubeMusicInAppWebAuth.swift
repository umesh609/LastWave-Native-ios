import Foundation
#if canImport(UIKit)
import UIKit
import WebKit

@MainActor
final class YouTubeMusicInAppWebAuthController: NSObject, WKNavigationDelegate, WKUIDelegate {
    private static let startURLString = "https://accounts.google.com/ServiceLogin?continue=https%3A%2F%2Fmusic.youtube.com%2F&service=youtube&hl=en"
    private static let safariUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    private static let authCookieNames: Set<String> = ["SAPISID", "__Secure-3PAPISID", "APISID", "__Secure-1PAPISID"]
    private static var activeController: YouTubeMusicInAppWebAuthController?

    private var continuation: CheckedContinuation<String, any Error>?
    private var hostController: UIViewController?
    private var webView: WKWebView?
    private var didFinish = false
    private var isCheckingCookies = false

    static func signIn() async throws -> String {
        activeController?.cancel()
        let controller = YouTubeMusicInAppWebAuthController()
        activeController = controller
        return try await withCheckedThrowingContinuation { cont in
            controller.continuation = cont
            controller.present()
        }
    }

    private func present() {
        guard let presenter = Self.topViewController() else {
            finish(.failure(LastWaveError.unauthorized("Unable to present the YouTube Music sign-in screen.")))
            return
        }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.customUserAgent = Self.safariUserAgent
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true
        self.webView = wv

        let vc = UIViewController()
        vc.title = "Sign in to YouTube Music"
        vc.view.backgroundColor = .systemBackground
        vc.navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel,
            target: self,
            action: #selector(cancelTapped)
        )
        vc.navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Done",
            style: .done,
            target: self,
            action: #selector(doneTapped)
        )

        wv.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(wv)
        NSLayoutConstraint.activate([
            wv.topAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.topAnchor),
            wv.bottomAnchor.constraint(equalTo: vc.view.bottomAnchor),
            wv.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor)
        ])

        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .pageSheet
        nav.presentationController?.delegate = self
        self.hostController = nav

        presenter.present(nav, animated: true)
        guard let url = URL(string: Self.startURLString) else {
            finish(.failure(LastWaveError.invalidURL(Self.startURLString)))
            return
        }
        wv.load(URLRequest(url: url))
    }

    @objc private func cancelTapped() {
        cancel()
    }

    @objc private func doneTapped() {
        captureCookies(failIfMissing: true)
    }

    private func cancel() {
        finish(.failure(LastWaveError.cancelled))
    }

    private func captureCookies(failIfMissing: Bool) {
        guard !didFinish, !isCheckingCookies, let store = webView?.configuration.websiteDataStore.httpCookieStore else { return }
        isCheckingCookies = true
        store.getAllCookies { [weak self] cookies in
            Task { @MainActor [weak self] in
                guard let self, !self.didFinish else { return }
                self.isCheckingCookies = false
                let relevant = cookies.filter { cookie in
                    let domain = cookie.domain.lowercased()
                    return domain.contains("youtube.com") || domain.contains("google.com")
                }
                let hasAuthCookie = relevant.contains { Self.authCookieNames.contains($0.name) && !$0.value.isEmpty }
                if hasAuthCookie {
                    let header = relevant
                        .filter { !$0.name.isEmpty && !$0.value.isEmpty }
                        .reduce(into: [String: String]()) { map, cookie in
                            if map[cookie.name] == nil || cookie.domain.lowercased().contains("youtube.com") {
                                map[cookie.name] = cookie.value
                            }
                        }
                        .map { "\($0.key)=\($0.value)" }
                        .joined(separator: "; ")
                    self.finish(.success(header))
                } else if failIfMissing {
                    self.finish(.failure(LastWaveError.unauthorized("Finish signing in to YouTube Music before tapping Done.")))
                }
            }
        }
    }

    private func finish(_ result: Result<String, any Error>) {
        guard !didFinish else { return }
        didFinish = true
        let cont = continuation
        continuation = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView = nil
        let host = hostController
        hostController = nil
        if Self.activeController === self {
            Self.activeController = nil
        }
        let resume: () -> Void = {
            switch result {
            case .success(let value): cont?.resume(returning: value)
            case .failure(let error): cont?.resume(throwing: error)
            }
        }
        if let host, host.presentingViewController != nil {
            host.dismiss(animated: true, completion: resume)
        } else {
            resume()
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let host = webView.url?.host?.lowercased(), host.contains("music.youtube.com") else { return }
        captureCookies(failIfMissing: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }
        finish(.failure(LastWaveError.unauthorized("YouTube Music sign-in failed to load: \(error.localizedDescription)")))
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(.failure(LastWaveError.unauthorized("YouTube Music sign-in page stopped unexpectedly. Please try again.")))
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let root = activeScene?.windows.first(where: \.isKeyWindow)?.rootViewController ?? activeScene?.windows.first?.rootViewController
        var current = root
        while let presented = current?.presentedViewController {
            current = presented
        }
        return current
    }
}

extension YouTubeMusicInAppWebAuthController: UIAdaptivePresentationControllerDelegate {
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        cancel()
    }
}
#endif