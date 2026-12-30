import Foundation
#if canImport(UIKit)
import UIKit
import WebKit

@MainActor
final class SpotifyInAppWebAuthController: NSObject, WKNavigationDelegate, WKUIDelegate {
    private static let safariUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private static var activeController: SpotifyInAppWebAuthController?

    private let authURL: URL
    private let callbackScheme: String
    private var continuation: CheckedContinuation<URL, any Error>?
    private var hostController: UIViewController?
    private var webView: WKWebView?
    private var didFinish = false

    init(authURL: URL, callbackScheme: String) {
        self.authURL = authURL
        self.callbackScheme = callbackScheme
        super.init()
    }

    func start() async throws -> URL {
        Self.activeController = self
        defer {
            if Self.activeController === self {
                Self.activeController = nil
            }
        }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, any Error>) in
            self.continuation = continuation
            self.present()
        }
    }


    private func present() {
        guard let presenter = Self.topViewController() else {
            finish(.failure(LastWaveError.unauthorized("Unable to present Spotify sign-in.")))
            return
        }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.customUserAgent = Self.safariUserAgent
        webView.translatesAutoresizingMaskIntoConstraints = false
        self.webView = webView

        let controller = UIViewController()
        controller.view.backgroundColor = .systemBackground
        controller.view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor),
            webView.topAnchor.constraint(equalTo: controller.view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: controller.view.bottomAnchor)
        ])
        controller.navigationItem.title = "Spotify"
        controller.navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel,
            target: self,
            action: #selector(cancelTapped)
        )

        let navigation = UINavigationController(rootViewController: controller)
        navigation.modalPresentationStyle = .pageSheet
        hostController = navigation
        webView.load(URLRequest(url: authURL))
        presenter.present(navigation, animated: true)
    }

    @objc private func cancelTapped() {
        finish(.failure(LastWaveError.unauthorized("Spotify sign-in was cancelled.")))
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        let window = windows.first(where: \.isKeyWindow) ?? windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }


    private func isCallbackURL(_ url: URL) -> Bool {
        url.scheme?.caseInsensitiveCompare(callbackScheme) == .orderedSame
    }

    private func finish(_ result: Result<URL, any Error>) {
        guard !didFinish else { return }
        didFinish = true
        let continuation = self.continuation
        self.continuation = nil
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView?.stopLoading()
        webView = nil

        guard let host = hostController else {
            continuation?.resume(with: result)
            return
        }
        hostController = nil
        if let presenter = host.presentingViewController {
            presenter.dismiss(animated: true) {
                continuation?.resume(with: result)
            }
        } else {
            continuation?.resume(with: result)
        }
    }

    private func handleLoadFailure(_ error: any Error) {
        if didFinish { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }
        finish(.failure(LastWaveError.unauthorized("Spotify sign-in failed to load: \(error.localizedDescription)")))
    }


    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        if let url = navigationAction.request.url, isCallbackURL(url) {
            decisionHandler(.cancel)
            finish(.success(url))
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        handleLoadFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        handleLoadFailure(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(.failure(LastWaveError.unauthorized("Spotify sign-in page stopped unexpectedly. Please try again.")))
    }


    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard navigationAction.targetFrame == nil, let url = navigationAction.request.url else { return nil }
        if isCallbackURL(url) {
            finish(.success(url))
        } else {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}

@MainActor
final class SpotifyCookieWebAuthController: NSObject, WKNavigationDelegate, WKUIDelegate {
    private static let loginURLString = "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F"
    private static let safariUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    private static var activeController: SpotifyCookieWebAuthController?

    private var continuation: CheckedContinuation<String, any Error>?
    private var hostController: UIViewController?
    private var webView: WKWebView?
    private var didFinish = false
    private var isCheckingCookies = false
    private var pollTask: Task<Void, Never>?

    static func signIn() async throws -> String {
        activeController?.cancel()
        let controller = SpotifyCookieWebAuthController()
        activeController = controller
        return try await withCheckedThrowingContinuation { cont in
            controller.continuation = cont
            controller.present()
        }
    }

    private func present() {
        guard let presenter = Self.topViewController() else {
            finish(.failure(LastWaveError.unauthorized("Unable to present the Spotify sign-in screen.")))
            return
        }
        guard let url = URL(string: Self.loginURLString) else {
            finish(.failure(LastWaveError.invalidURL(Self.loginURLString)))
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
        vc.title = "Sign in to Spotify"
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
        wv.load(URLRequest(url: url))
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1500))
                guard let self, !Task.isCancelled, !self.didFinish else { break }
                self.captureSpDcCookie(failIfMissing: false)
            }
        }
    }

    @objc private func cancelTapped() {
        cancel()
    }

    @objc private func doneTapped() {
        captureSpDcCookie(failIfMissing: true)
    }

    private func cancel() {
        finish(.failure(LastWaveError.cancelled))
    }

    private func captureSpDcCookie(failIfMissing: Bool) {
        guard !didFinish, !isCheckingCookies, let store = webView?.configuration.websiteDataStore.httpCookieStore else { return }
        isCheckingCookies = true
        store.getAllCookies { [weak self] cookies in
            Task { @MainActor [weak self] in
                guard let self, !self.didFinish else { return }
                self.isCheckingCookies = false
                if let spdc = cookies.first(where: { cookie in
                    cookie.domain.lowercased().contains("spotify.com")
                        && cookie.name == "sp_dc"
                        && cookie.value.count >= 20
                })?.value {
                    self.finish(.success("sp_dc=\(spdc)"))
                } else if failIfMissing {
                    self.finish(.failure(LastWaveError.unauthorized("Finish signing in to Spotify before tapping Done.")))
                }
            }
        }
    }

    private func finish(_ result: Result<String, any Error>) {
        guard !didFinish else { return }
        didFinish = true
        pollTask?.cancel()
        pollTask = nil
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

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        guard let host = webView.url?.host?.lowercased(), host.contains("spotify.com") else { return }
        captureSpDcCookie(failIfMissing: false)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let host = webView.url?.host?.lowercased(), host.contains("spotify.com") else { return }
        captureSpDcCookie(failIfMissing: false)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let host = webView.url?.host?.lowercased(), host.contains("spotify.com") else { return }
        captureSpDcCookie(failIfMissing: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }
        finish(.failure(LastWaveError.unauthorized("Spotify sign-in failed to load: \(error.localizedDescription)")))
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
        finish(.failure(LastWaveError.unauthorized("Spotify sign-in page stopped unexpectedly. Please try again.")))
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

extension SpotifyCookieWebAuthController: UIAdaptivePresentationControllerDelegate {
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        cancel()
    }
}
#endif
