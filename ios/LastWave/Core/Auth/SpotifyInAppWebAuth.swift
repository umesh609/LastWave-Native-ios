import Foundation
#if canImport(UIKit)
import UIKit
import WebKit

/// In-app Spotify authorization sheet used when `ASWebAuthenticationSession` cannot
/// deliver the `lastwave://callback` redirect back to the app — most notably inside
/// LiveContainer, where the host app doesn't register the guest app's custom URL
/// scheme with iOS.
///
/// The sheet loads Spotify's authorize page in a `WKWebView` and intercepts the
/// redirect to `lastwave://callback` inside `WKNavigationDelegate` before iOS tries
/// to open the unregistered scheme. This keeps the PKCE sign-in flow working in both
/// a normal install and LiveContainer.
@MainActor
final class SpotifyInAppWebAuthController: NSObject, @preconcurrency WKNavigationDelegate, @preconcurrency WKUIDelegate {
    private static let safariUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    /// Keeps the controller (and therefore the web view delegate callbacks) alive while
    /// the authorization sheet is on screen.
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

    // MARK: - Presentation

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

    // MARK: - Completion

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
        // Navigation cancellations are normal here: we cancel the callback redirect
        // ourselves and dismiss the sheet after a successful login.
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }
        finish(.failure(LastWaveError.unauthorized("Spotify sign-in failed to load: \(error.localizedDescription)")))
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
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

    // MARK: - WKUIDelegate

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // Keep target="_blank" links inside the same sheet so we can intercept callbacks.
        guard navigationAction.targetFrame == nil, let url = navigationAction.request.url else { return nil }
        if isCallbackURL(url) {
            finish(.success(url))
        } else {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}
#endif
