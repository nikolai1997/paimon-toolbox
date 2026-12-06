import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class CloudGameFloatingWindowController: NSObject, NSWindowDelegate {
    private static let frameAutosaveName = "CloudGameFloatingWindow"
    private static let windowedBehavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenPrimary]
    private(set) var isPresented = false
    private(set) var isFullScreen = false
    private(set) var isTransitioningFullScreen = false
    var isPinned = true {
        didSet {
            if !isFullScreen { window?.level = isPinned ? .floating : .normal }
        }
    }
    @ObservationIgnored private(set) var window: NSWindow?
    @ObservationIgnored private var returnAfterFullScreen = false
    @ObservationIgnored private weak var mainWindow: NSWindow?
    @ObservationIgnored private weak var store: AppStore?
    @ObservationIgnored private weak var browser: CloudGameBrowser?

    func present(store: AppStore, browser: CloudGameBrowser, open: @escaping () -> Void) {
        if isPresented {
            show()
            return
        }
        guard let webView = browser.webView else { return }
        self.store = store
        self.browser = browser
        mainWindow = webView.window ?? NSApp.mainWindow

        let visibleFrame = (mainWindow?.screen ?? NSScreen.main)?.visibleFrame
        let width = min(960, (visibleFrame?.width ?? 1000) - 40)
        let height = min(580, (visibleFrame?.height ?? 660) - 80)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "云·原神"
        window.contentMinSize = NSSize(width: 520, height: 320)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.level = isPinned ? .floating : .normal
        window.collectionBehavior = Self.windowedBehavior
        window.setFrameAutosaveName(Self.frameAutosaveName)
        if !window.setFrameUsingName(Self.frameAutosaveName) {
            window.center()
        }
        window.delegate = self
        self.window = window

        // Only one host may attach the active game page at a time.
        isPresented = true
        window.contentView = NSHostingView(rootView: CloudGameFloatingView(
            browser: browser, floatingWindow: self, open: open
        ))
        browser.moveLoginPopup(to: window)
        show()
    }

    func show() {
        window?.makeKeyAndOrderFront(nil)
    }

    func toggleFullScreen() {
        guard !isTransitioningFullScreen else { return }
        window?.toggleFullScreen(nil)
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
        isTransitioningFullScreen = true
        isFullScreen = true
        // Let AppKit move the window to its own Space and manage the title bar.
        window.collectionBehavior = .fullScreenPrimary
        window.level = .normal
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
        isTransitioningFullScreen = false
        if returnAfterFullScreen {
            toggleFullScreen()
        } else if let webView = browser?.webView {
            window.makeFirstResponder(webView)
        }
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
        isTransitioningFullScreen = true
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
        restoreWindowedMode(window)
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        guard window === self.window else { return }
        restoreWindowedMode(window)
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        guard window === self.window else { return }
        isTransitioningFullScreen = false
        returnAfterFullScreen = false
    }

    private func restoreWindowedMode(_ window: NSWindow) {
        isTransitioningFullScreen = false
        isFullScreen = false
        window.collectionBehavior = Self.windowedBehavior
        window.level = isPinned ? .floating : .normal
        if returnAfterFullScreen {
            returnAfterFullScreen = false
            returnToMainWindow()
        }
    }

    func returnToMainWindow() {
        if isFullScreen || isTransitioningFullScreen {
            returnAfterFullScreen = true
            toggleFullScreen()
            return
        }
        let mainWindow = mainWindow
        store?.searchText = ""
        store?.selectedSection = .cloudGame
        window?.close()
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
        browser?.moveLoginPopup(to: mainWindow)
        window.delegate = nil
        window.contentView = nil
        self.window = nil
        mainWindow = nil
        store = nil
        browser = nil
        isFullScreen = false
        isTransitioningFullScreen = false
        returnAfterFullScreen = false
        isPresented = false
    }
}

private struct CloudGameFloatingView: View {
    let browser: CloudGameBrowser
    let floatingWindow: CloudGameFloatingWindowController
    let open: () -> Void
    @AppStorage(AppAppearanceSettings.themeKey) private var themeRawValue = AppTheme.system.rawValue

    var body: some View {
        CloudGameView(browser: browser, floatingWindow: floatingWindow, isFloatingWindow: true, open: open)
            .preferredColorScheme((AppTheme(rawValue: themeRawValue) ?? .system).preferredColorScheme)
    }
}
