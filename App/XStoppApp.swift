import SwiftUI
import WebKit
import SafariServices

@main
struct XStoppApp: App {
    var body: some Scene {
        WindowGroup {
            WebContainer()
                .ignoresSafeArea()
        }
    }
}

struct WebContainer: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> WebViewController {
        WebViewController()
    }

    func updateUIViewController(_ controller: WebViewController, context: Context) {}
}

final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private var webView: WKWebView!
    private var themeObservation: NSKeyValueObservation?
    private let homeURL = URL(string: "https://x.com/home")!

    /// Domener som åpnes inne i appen. Alt annet åpnes i et Safari-vindu oppå.
    private static let inAppDomains = ["x.com", "twitter.com", "t.co", "appleid.apple.com", "accounts.google.com"]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // holder deg innlogget
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        // Ser ut som vanlig Safari for x.com
        let parts = UIDevice.current.systemVersion.split(separator: ".")
        let version = parts.prefix(2).joined(separator: ".")
        config.applicationNameForUserAgent = "Version/\(version) Mobile/15E148 Safari/604.1"

        // Sperren mot videoscrolling, kjøres før x.com laster
        if let url = Bundle.main.url(forResource: "noscroll", withExtension: "js"),
           let source = try? String(contentsOf: url, encoding: .utf8) {
            let script = WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
            config.userContentController.addUserScript(script)
        }

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        // Farge bak statuslinjen følger X sitt tema (lyst/mørkt)
        themeObservation = webView.observe(\.themeColor, options: [.initial, .new]) { [weak self] webView, _ in
            guard let self else { return }
            let color = webView.themeColor ?? webView.underPageBackgroundColor ?? .systemBackground
            self.view.backgroundColor = color
            self.view.window?.overrideUserInterfaceStyle = Self.isDark(color) ? .dark : .light
        }

        webView.load(URLRequest(url: homeURL))
    }

    private static func isDark(_ color: UIColor) -> Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return false }
        return (0.299 * r + 0.587 * g + 0.114 * b) < 0.5
    }

    private static func isInApp(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return inAppDomains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private func openOutside(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        let safari = SFSafariViewController(url: url)
        present(safari, animated: true)
    }

    // MARK: - Navigasjon

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }

        // Interne sider (about:blank, blob:, data:) er alltid ok
        if scheme == "about" || scheme == "blob" || scheme == "data" {
            decisionHandler(.allow)
            return
        }

        // mailto:, tel: osv. åpnes i riktig app. twitter:// blokkeres så den ekte X-appen ikke åpnes.
        if scheme != "http" && scheme != "https" {
            if scheme != "twitter" && scheme != "x" {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
            return
        }

        // Innhold i rammer (videoer, captcha ved innlogging) skal alltid få laste
        if let frame = navigationAction.targetFrame, !frame.isMainFrame {
            decisionHandler(.allow)
            return
        }

        if Self.isInApp(url) {
            decisionHandler(.allow)
        } else {
            openOutside(url)
            decisionHandler(.cancel)
        }
    }

    // Lenker som vil åpne nytt vindu (target="_blank")
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            if Self.isInApp(url) {
                webView.load(URLRequest(url: url))
            } else {
                openOutside(url)
            }
        }
        return nil
    }

    // Last siden på nytt hvis nettleserprosessen krasjer i bakgrunnen
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}
