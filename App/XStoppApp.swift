import SwiftUI
import WebKit
import SafariServices

@main
struct XStoppApp: App {
    var body: some Scene {
        WindowGroup {
            WebContainer()
                .ignoresSafeArea()
                .statusBarHidden(true) // ingen klokke/batteri-linje øverst
        }
    }
}

struct WebContainer: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> WebViewController {
        WebViewController()
    }

    func updateUIViewController(_ controller: WebViewController, context: Context) {}
}

/// Nettleser som lar X-toppen gå helt opp til kanten, på linje med Dynamic Island.
/// Toppen av «trygg sone» settes til 0, resten (bunnlinjen, sidene) beholdes.
final class FullScreenWebView: WKWebView {
    override var safeAreaInsets: UIEdgeInsets {
        let insets = super.safeAreaInsets
        return UIEdgeInsets(top: 0, left: insets.left, bottom: insets.bottom, right: insets.right)
    }
}

final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, UIGestureRecognizerDelegate {
    private var webView: WKWebView!
    private static let zoomKey = "pageZoom"

    /// Lagret sidestørrelse (1.0 = 100 %)
    private var zoom: CGFloat {
        get {
            let value = UserDefaults.standard.double(forKey: Self.zoomKey)
            return value == 0 ? 1.0 : CGFloat(value)
        }
        set { UserDefaults.standard.set(Double(newValue), forKey: Self.zoomKey) }
    }

    override var prefersStatusBarHidden: Bool { true }
    private var themeObservation: NSKeyValueObservation?
    /// Settes når vi har sett at du er innlogget i denne økten (så utlogging også lagres)
    private var sawLoginThisSession = false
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

        webView = FullScreenWebView(frame: .zero, configuration: config)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.pageZoom = zoom
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        // Trykk med tre fingre for å endre sidestørrelse
        let tap = UITapGestureRecognizer(target: self, action: #selector(showZoomMenu))
        tap.numberOfTouchesRequired = 3
        tap.delegate = self
        webView.addGestureRecognizer(tap)

        // Bakgrunnsfargen følger X sitt tema (lyst/mørkt)
        themeObservation = webView.observe(\.themeColor, options: [.initial, .new]) { [weak self] webView, _ in
            guard let self else { return }
            let color = webView.themeColor ?? webView.underPageBackgroundColor ?? .systemBackground
            self.view.backgroundColor = color
            self.view.window?.overrideUserInterfaceStyle = Self.isDark(color) ? .dark : .light
        }

        // Lagre innloggingen når appen går i bakgrunnen
        NotificationCenter.default.addObserver(self, selector: #selector(backupLogin),
                                               name: UIApplication.willResignActiveNotification, object: nil)

        // Legg tilbake lagret innlogging før x.com lastes, hvis den mangler
        restoreLoginThenLoad()
    }

    // MARK: - Sidestørrelse

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    @objc private func showZoomMenu() {
        guard presentedViewController == nil else { return }
        let percent = Int((zoom * 100).rounded())
        let sheet = UIAlertController(title: "Sidestørrelse: \(percent) %",
                                      message: "Trykk med tre fingre for å åpne denne menyen igjen.",
                                      preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Større", style: .default) { [weak self] _ in
            self?.changeZoom(by: 0.1)
        })
        sheet.addAction(UIAlertAction(title: "Mindre", style: .default) { [weak self] _ in
            self?.changeZoom(by: -0.1)
        })
        sheet.addAction(UIAlertAction(title: "Tilbakestill (100 %)", style: .default) { [weak self] _ in
            self?.setZoom(1.0)
        })
        sheet.addAction(UIAlertAction(title: "Ferdig", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        }
        present(sheet, animated: true)
    }

    /// Endrer størrelsen og åpner menyen igjen, så man kan trykke flere ganger på rad
    private func changeZoom(by step: CGFloat) {
        setZoom(zoom + step)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.showZoomMenu()
        }
    }

    private func setZoom(_ value: CGFloat) {
        let rounded = (value * 10).rounded() / 10
        let clamped = min(max(rounded, 0.5), 2.0)
        zoom = clamped
        webView.pageZoom = clamped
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
    // MARK: - Holde deg innlogget

    private func restoreLoginThenLoad() {
        let store = webView.configuration.websiteDataStore.httpCookieStore
        store.getAllCookies { [weak self] existing in
            guard let self else { return }
            if CookieVault.hasLogin(existing) {
                self.sawLoginThisSession = true
                self.webView.load(URLRequest(url: self.homeURL))
                return
            }
            let saved = CookieVault.load()
            let group = DispatchGroup()
            for cookie in saved {
                group.enter()
                store.setCookie(cookie) { group.leave() }
            }
            group.notify(queue: .main) {
                self.webView.load(URLRequest(url: self.homeURL))
            }
        }
    }

    @objc private func backupLogin() {
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self else { return }
            if CookieVault.hasLogin(cookies) {
                self.sawLoginThisSession = true
                CookieVault.save(cookies)
            } else if self.sawLoginThisSession {
                CookieVault.save(cookies) // du har logget ut: glem innloggingen
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        backupLogin()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}
