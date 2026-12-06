import AppKit
import Observation
import OSLog
import WebKit

@MainActor
@Observable
final class CloudGameBrowser: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    static let url = URL(string: "https://ys.mihoyo.com/cloud/")!
    private static let logger = Logger(subsystem: "com.nikolai.paimon-toolbox", category: "CloudGame")
    private static let profileIDsKey = "cloudGame.websiteProfileIDs"
    private(set) var webView: WKWebView?
    private(set) var isLoading = false
    var errorMessage: String?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var accountID: String?
    @ObservationIgnored private let defaults: UserDefaults
    private var websiteDataStore: WKWebsiteDataStore?
    @ObservationIgnored private var popupWindow: NSWindow?
    var popupWebView: WKWebView? { popupWindow?.contentView as? WKWebView }
    var hasWebsiteSession: Bool { websiteDataStore != nil }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
    }

    static func openInBrowser() {
        NSWorkspace.shared.open(url)
    }

    func accountDidChange(from previousAccountID: String?, to accountID: String?) {
        guard previousAccountID != accountID else { return }
        if self.accountID != accountID {
            close()
            websiteDataStore = nil
            self.accountID = nil
        }
        discardWebsiteData(for: previousAccountID)
        if accountID == nil {
            // A guest profile left by an older build must not reappear after sign-out.
            discardWebsiteData(for: nil)
        }
    }

    func clearWebsiteLogin() {
        guard hasWebsiteSession else { return }
        discardWebsiteData(for: accountID)
    }

    func discardWebsiteData(for accountID: String?) {
        if self.accountID == accountID {
            close()
            websiteDataStore = nil
        }
        var profiles = profileIDs
        guard let value = profiles.removeValue(forKey: Self.profileKey(for: accountID)),
              let identifier = UUID(uuidString: value) else { return }
        defaults.set(profiles, forKey: Self.profileIDsKey)
        // Retire the identifier before clearing data so reopening cannot race the cleanup.
        WKWebsiteDataStore(forIdentifier: identifier).removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast,
            completionHandler: {}
        )
    }

    func open(session: MapWebSessionContext) async {
        guard webView == nil, !isLoading else { return }
        generation = UUID()
        let expectedGeneration = generation
        let dataStore = dataStore(for: session.accountID)
        isLoading = true
        errorMessage = nil
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self

        // Keep website-issued cookies intact and use the toolbox account only to fill missing cookies.
        let cookies = OfficialMapNavigationPolicy.cookies(for: session, persistent: false)
        if !cookies.isEmpty {
            let cookieStore = dataStore.httpCookieStore
            let existing = await cookieStore.allCookies()
            guard generation == expectedGeneration, !Task.isCancelled else { return }
            for cookie in cookies where !existing.contains(where: {
                $0.name == cookie.name && $0.domain == cookie.domain && $0.path == cookie.path
            }) {
                await cookieStore.setCookie(cookie)
                guard generation == expectedGeneration, !Task.isCancelled else { return }
            }
        }
        guard generation == expectedGeneration, !Task.isCancelled else { return }
        webView = view
        view.load(URLRequest(url: Self.url, timeoutInterval: 30))
    }

    func close() {
        generation = UUID()
        closePopup()
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView?.loadHTMLString("", baseURL: nil)
        webView?.removeFromSuperview()
        webView = nil
        isLoading = false
        errorMessage = nil
    }

    private var profileIDs: [String: String] {
        defaults.dictionary(forKey: Self.profileIDsKey) as? [String: String] ?? [:]
    }

    private static func profileKey(for accountID: String?) -> String {
        accountID.map { "account:\($0)" } ?? "guest"
    }

    private func dataStore(for accountID: String?) -> WKWebsiteDataStore {
        if self.accountID == accountID, let websiteDataStore { return websiteDataStore }
        var profiles = profileIDs
        let key = Self.profileKey(for: accountID)
        let identifier = profiles[key].flatMap(UUID.init(uuidString:)) ?? UUID()
        if profiles[key] != identifier.uuidString {
            profiles[key] = identifier.uuidString
            defaults.set(profiles, forKey: Self.profileIDsKey)
        }
        let store = WKWebsiteDataStore(forIdentifier: identifier)
        self.accountID = accountID
        websiteDataStore = store
        return store
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        isLoading = false
        errorMessage = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(webView, error: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fail(webView, error: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === popupWebView {
            Self.logger.error("Cloud login window content process terminated")
            closePopup()
            return
        }
        guard webView === self.webView else { return }
        isLoading = false
        errorMessage = "云游戏页面已停止运行，请重新打开。"
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard webView === self.webView || webView === popupWebView,
              let url = action.request.url else { return .cancel }
        if action.targetFrame == nil {
            return Self.allowsPopup(url, opener: action.sourceFrame.request.url) ? .allow : .cancel
        }
        if action.targetFrame?.isMainFrame == false { return .allow }
        if Self.isOfficialURL(url) || (webView === popupWebView && url.absoluteString == "about:blank") {
            return .allow
        }
        Self.logger.notice("Cloud top-level navigation denied; scheme=\(url.scheme ?? "none", privacy: .public) host=\(url.host ?? "none", privacy: .private)")
        if action.navigationType == .linkActivated, url.scheme == "https", url.user == nil, url.password == nil {
            NSWorkspace.shared.open(url)
        }
        return .cancel
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard webView === self.webView, popupWindow == nil, let url = action.request.url,
              Self.allowsPopup(url, opener: action.sourceFrame.request.url) else {
            Self.logger.notice("Cloud popup declined")
            return nil
        }
        // Return the child so WebKit preserves window.opener and handles its first load.
        let child = WKWebView(frame: .zero, configuration: configuration)
        child.navigationDelegate = self
        child.uiDelegate = self
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 650),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
        )
        window.title = "云·原神登录与验证"
        window.isReleasedWhenClosed = false
        window.contentView = child
        window.delegate = self
        popupWindow = window
        window.center()
        moveLoginPopup(to: webView.window)
        window.makeKeyAndOrderFront(nil)
        Self.logger.notice("Cloud popup opened")
        return child
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard webView === popupWebView else { return }
        closePopup()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === popupWindow else { return }
        closePopup(shouldCloseWindow: false)
    }

    private func closePopup(shouldCloseWindow: Bool = true) {
        guard let window = popupWindow else { return }
        moveLoginPopup(to: nil)
        popupWebView?.navigationDelegate = nil
        popupWebView?.uiDelegate = nil
        popupWebView?.stopLoading()
        window.contentView = nil
        window.delegate = nil
        popupWindow = nil
        if shouldCloseWindow { window.close() }
    }

    func moveLoginPopup(to parent: NSWindow?) {
        guard let window = popupWindow, window.parent !== parent else { return }
        window.parent?.removeChildWindow(window)
        parent?.addChildWindow(window, ordered: .above)
    }

    static func allowsPopup(_ url: URL, opener: URL?) -> Bool {
        guard let opener, isOfficialURL(opener) else { return false }
        return isOfficialURL(url) || url.absoluteString == "about:blank"
    }

    private static func isOfficialURL(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased(),
              url.user == nil, url.password == nil else { return false }
        return ["mihoyo.com", "miyoushe.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private func fail(_ view: WKWebView, error: Error) {
        let failure = error as NSError
        guard view === webView || view === popupWebView,
              !(failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled) else { return }
        let isPopup = view === popupWebView
        Self.logger.error("Cloud navigation failed: domain=\(failure.domain, privacy: .public) code=\(failure.code, privacy: .public) popup=\(isPopup, privacy: .public)")
        guard view === webView else { return }
        isLoading = false
        errorMessage = "云·原神页面未能加载。请重试，或在浏览器中打开官方网页。"
    }
}
