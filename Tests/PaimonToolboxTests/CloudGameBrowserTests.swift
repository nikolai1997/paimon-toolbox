import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import PaimonToolbox

@MainActor
final class CloudGameBrowserTests: XCTestCase {
    func testPopupAllowsOnlyOfficialHTTPSOrBlankFromOfficialPage() throws {
        let official = CloudGameBrowser.url
        let blank = try XCTUnwrap(URL(string: "about:blank"))
        XCTAssertTrue(CloudGameBrowser.allowsPopup(blank, opener: official))
        for url in ["https://passport.mihoyo.com/", "https://www.miyoushe.com/"] {
            XCTAssertTrue(CloudGameBrowser.allowsPopup(try XCTUnwrap(URL(string: url)), opener: official))
        }
        for url in ["https://mihoyo.com.example.com/", "http://ys.mihoyo.com/", "https://name@ys.mihoyo.com/", "about:srcdoc"] {
            XCTAssertFalse(CloudGameBrowser.allowsPopup(try XCTUnwrap(URL(string: url)), opener: official))
        }
        XCTAssertFalse(CloudGameBrowser.allowsPopup(official, opener: nil))
        XCTAssertFalse(CloudGameBrowser.allowsPopup(blank, opener: URL(string: "https://example.com/")))
    }

    func testPopupKeepsOpenerAndSharesSessionUntilItCloses() async throws {
        let browser = CloudGameBrowser(defaults: try makeDefaults())
        defer { browser.discardWebsiteData(for: nil) }
        await browser.open(session: .guest)
        let original = try XCTUnwrap(browser.webView)
        original.stopLoading()
        original.loadHTMLString("<html><body>Cloud popup test</body></html>", baseURL: CloudGameBrowser.url)
        try await eventually {
            (try? await original.evaluateJavaScript("document.body?.textContent")) as? String == "Cloud popup test"
        }
        _ = try await original.evaluateJavaScript("window.open('about:blank'); true")
        try await eventually { browser.popupWebView != nil }
        let child = try XCTUnwrap(browser.popupWebView)
        XCTAssertTrue(child.configuration.websiteDataStore === original.configuration.websiteDataStore)
        let hasOpener = try await child.evaluateJavaScript("window.opener !== null") as? Bool
        XCTAssertEqual(hasOpener, true)
        XCTAssertTrue(browser.webView === original)

        _ = try? await child.evaluateJavaScript("window.close()")
        try await eventually { browser.popupWebView == nil }
        XCTAssertTrue(browser.webView === original)

        _ = try await original.evaluateJavaScript("window.open('about:blank'); true")
        try await eventually { browser.popupWebView != nil }
        browser.close()
        XCTAssertNil(browser.popupWebView)
        XCTAssertNil(browser.webView)
    }

    private func eventually(file: StaticString = #filePath, line: UInt = #line, _ predicate: () async -> Bool) async throws {
        for _ in 0..<100 {
            if await predicate() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Timed out waiting for WebKit", file: file, line: line)
        throw CancellationError()
    }

    func testAccountChangeAndSignOutClearCloudSession() async throws {
        let browser = CloudGameBrowser(defaults: try makeDefaults())
        defer { browser.discardWebsiteData(for: "account-a") }
        await browser.open(session: MapWebSessionContext(accountID: "account-a", cookies: []))
        let original = try XCTUnwrap(browser.webView)
        let originalStore = original.configuration.websiteDataStore.identifier
        browser.accountDidChange(from: "account-a", to: "account-a")
        XCTAssertTrue(browser.webView === original)
        browser.accountDidChange(from: "account-a", to: "account-b")
        XCTAssertNil(browser.webView)

        await browser.open(session: MapWebSessionContext(accountID: "account-b", cookies: []))
        let secondStore = try XCTUnwrap(browser.webView).configuration.websiteDataStore.identifier
        XCTAssertNotEqual(secondStore, originalStore)
        browser.close()
        browser.accountDidChange(from: "account-b", to: nil)
        XCTAssertNil(browser.webView)
        XCTAssertFalse(browser.isLoading)

        await browser.open(session: MapWebSessionContext(accountID: "account-a", cookies: []))
        let newStore = try XCTUnwrap(browser.webView).configuration.websiteDataStore.identifier
        XCTAssertNotEqual(newStore, originalStore)
    }

    func testClosingGamePreservesWebsiteLoginDataAcrossBrowserInstances() async throws {
        let defaults = try makeDefaults()
        let browser = CloudGameBrowser(defaults: defaults)
        defer { browser.discardWebsiteData(for: nil) }
        await browser.open(session: .guest)
        let original = try XCTUnwrap(browser.webView)
        let originalStore = original.configuration.websiteDataStore
        XCTAssertTrue(originalStore.isPersistent)
        let identifier = try XCTUnwrap(originalStore.identifier)
        try await loadTestPage(original)
        _ = try await original.evaluateJavaScript("""
            localStorage.setItem('test-cloud-account', 'remembered');
            document.cookie = 'test_cloud_session=remembered; Secure; path=/; max-age=3600';
            """)

        await browser.open(session: .guest)
        XCTAssertTrue(browser.webView === original)

        browser.close()
        XCTAssertNil(browser.webView)
        XCTAssertFalse(browser.isLoading)

        await browser.open(session: .guest)
        let reopened = try XCTUnwrap(browser.webView)
        XCTAssertFalse(reopened === original)
        XCTAssertTrue(reopened.configuration.websiteDataStore === originalStore)
        browser.close()

        let restarted = CloudGameBrowser(defaults: defaults)
        defer { restarted.close() }
        await restarted.open(session: .guest)
        let restored = try XCTUnwrap(restarted.webView)
        XCTAssertEqual(restored.configuration.websiteDataStore.identifier, identifier)
        try await loadTestPage(restored)
        let restoredAccount = try await restored.evaluateJavaScript("localStorage.getItem('test-cloud-account')") as? String
        let restoredCookies = try await restored.evaluateJavaScript("document.cookie") as? String
        XCTAssertEqual(restoredAccount, "remembered")
        XCTAssertTrue(restoredCookies?.contains("test_cloud_session=remembered") == true)
    }

    func testAccountTransitionsAndExplicitClearCannotRestorePriorGuestProfile() async throws {
        let browser = CloudGameBrowser(defaults: try makeDefaults())
        defer { browser.discardWebsiteData(for: nil) }
        await browser.open(session: .guest)
        let guest = try XCTUnwrap(browser.webView).configuration.websiteDataStore.identifier
        browser.close()
        browser.accountDidChange(from: nil, to: "account-a")
        await browser.open(session: MapWebSessionContext(accountID: "account-a", cookies: []))
        browser.accountDidChange(from: "account-a", to: nil)

        await browser.open(session: .guest)
        let newGuest = try XCTUnwrap(browser.webView).configuration.websiteDataStore.identifier
        XCTAssertNotEqual(newGuest, guest)
        browser.close()
        XCTAssertTrue(browser.hasWebsiteSession)
        browser.clearWebsiteLogin()
        XCTAssertFalse(browser.hasWebsiteSession)
        await browser.open(session: .guest)
        XCTAssertNotEqual(browser.webView?.configuration.websiteDataStore.identifier, newGuest)
    }

    func testFloatingWindowMovesTheSameDocumentBackToTheMainWindow() async throws {
        _ = NSApplication.shared
        let store = AppStore()
        store.selectedSection = .cloudGame
        let browser = CloudGameBrowser(defaults: try makeDefaults())
        let floatingWindow = CloudGameFloatingWindowController()
        let mainWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 540),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        mainWindow.isReleasedWhenClosed = false
        defer {
            floatingWindow.window?.close()
            mainWindow.close()
            browser.discardWebsiteData(for: nil)
        }
        mainWindow.contentView = NSHostingView(rootView: CloudGameView(
            browser: browser, floatingWindow: floatingWindow, open: {}
        ))
        mainWindow.orderFront(nil)
        await browser.open(session: .guest)
        let webView = try XCTUnwrap(browser.webView)
        webView.stopLoading()
        webView.loadHTMLString("<body>Cloud window test</body>", baseURL: CloudGameBrowser.url)
        try await eventually { webView.window === mainWindow }
        try await eventually {
            (try? await webView.evaluateJavaScript("document.body?.textContent")) as? String == "Cloud window test"
        }
        _ = try await webView.evaluateJavaScript("window.gameState = 42")
        _ = try await webView.evaluateJavaScript("window.open('about:blank'); true")
        try await eventually { browser.popupWebView?.window?.parent === mainWindow }

        floatingWindow.present(store: store, browser: browser, open: {})
        let panel = try XCTUnwrap(floatingWindow.window)
        try await eventually { webView.window === panel }
        XCTAssertTrue(browser.popupWebView?.window?.parent === panel)
        XCTAssertEqual(panel.level, .floating)
        floatingWindow.isPinned = false
        XCTAssertEqual(panel.level, .normal)

        let windowedFrame = panel.frame
        floatingWindow.isPinned = true
        let greenButton = try XCTUnwrap(panel.standardWindowButton(.zoomButton))
        greenButton.performClick(nil)
        try await eventually { floatingWindow.isFullScreen && !floatingWindow.isTransitioningFullScreen }
        XCTAssertTrue(panel.styleMask.contains(.fullScreen))
        XCTAssertTrue(webView.window === panel)
        // Wait until the native exit control is ready at the end of the Space animation.
        try await eventually { panel.standardWindowButton(.zoomButton)?.isEnabled == true }
        let fullScreenButton = try XCTUnwrap(panel.standardWindowButton(.zoomButton))
        fullScreenButton.performClick(nil)
        try await eventually { !floatingWindow.isFullScreen && !panel.styleMask.contains(.fullScreen) }
        XCTAssertTrue(panel.styleMask.contains(.titled))
        XCTAssertEqual(panel.frame, windowedFrame)
        XCTAssertEqual(panel.level, .floating)

        store.selectedSection = .planner
        store.searchText = "原神"
        XCTAssertTrue(webView.window === panel)
        floatingWindow.returnToMainWindow()
        try await eventually { webView.window === mainWindow }
        XCTAssertTrue(browser.popupWebView?.window?.parent === mainWindow)
        XCTAssertEqual(store.selectedSection, .cloudGame)
        XCTAssertEqual(store.searchText, "")
        XCTAssertFalse(floatingWindow.isPresented)
        let gameState = try await webView.evaluateJavaScript("window.gameState") as? Int
        XCTAssertEqual(gameState, 42)
    }

    private func makeDefaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: "CloudGameBrowserTests.\(UUID().uuidString)"))
    }

    private func loadTestPage(_ webView: WKWebView) async throws {
        webView.stopLoading()
        webView.loadHTMLString("<html><body>Cloud login test</body></html>", baseURL: CloudGameBrowser.url)
        try await eventually {
            (try? await webView.evaluateJavaScript("document.body?.textContent")) as? String == "Cloud login test"
        }
    }
}
