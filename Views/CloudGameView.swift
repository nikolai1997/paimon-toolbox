import SwiftUI
import WebKit

struct CloudGameView: View {
    @Bindable var browser: CloudGameBrowser
    @Bindable var floatingWindow: CloudGameFloatingWindowController
    var isFloatingWindow = false
    var popOut: () -> Void = {}
    let open: () -> Void
    @State private var isConfirmingClearLogin = false

    private var isFullScreen: Bool { isFloatingWindow && floatingWindow.isFullScreen }

    var body: some View {
        VStack(spacing: 0) {
            if !isFullScreen {
                header
                Divider()
            }
            if !isFloatingWindow && floatingWindow.isPresented {
                ContentUnavailableView {
                    Label("云·原神已在浮窗中打开", systemImage: "pip")
                } actions: {
                    Button("显示浮窗", systemImage: "pip.enter", action: floatingWindow.show)
                    Button("返回主窗口", systemImage: "pip.exit", action: floatingWindow.returnToMainWindow)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                gameContent
            }
        }
        .accessibilityIdentifier(isFloatingWindow ? "floating-cloud-game-workspace" : "cloud-game-workspace")
        .confirmationDialog("清除云·原神网页登录？", isPresented: $isConfirmingClearLogin, titleVisibility: .visible) {
            Button("清除云·原神登录", role: .destructive) {
                browser.clearWebsiteLogin()
                if isFloatingWindow { floatingWindow.returnToMainWindow() }
            }
        } message: {
            Text("当前游戏会关闭。此操作不会清除工具箱账号或祈愿记录。")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Label("云·原神", systemImage: "gamecontroller")
                .font(.title3.weight(.semibold))
            if !isFloatingWindow {
                Text("切换栏目后游戏仍在运行，可能继续消耗云游戏时长。未自动登录时请在网页中登录。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if isFloatingWindow {
                Button(action: floatingWindow.toggleFullScreen) {
                    Label("全屏", systemImage: "arrow.up.left.and.arrow.down.right")
                        .labelStyle(.iconOnly)
                }
                .help("进入 macOS 全屏")
                Toggle(isOn: $floatingWindow.isPinned) {
                    Image(systemName: floatingWindow.isPinned ? "pin.fill" : "pin")
                }
                .toggleStyle(.button)
                .help(floatingWindow.isPinned ? "取消置顶" : "置顶云·原神")
                .accessibilityLabel("云·原神置顶")
                Button(action: floatingWindow.returnToMainWindow) {
                    Label("返回主窗口", systemImage: "pip.exit")
                        .labelStyle(.iconOnly)
                }
                .help("返回主窗口")
            } else {
                Button(action: popOut) {
                    Label("浮窗显示云·原神", systemImage: "pip.enter")
                        .labelStyle(.iconOnly)
                }
                .help("浮窗显示云·原神")
                .disabled(browser.webView == nil && !floatingWindow.isPresented)
            }
            if (isFloatingWindow || !floatingWindow.isPresented) && (browser.webView != nil || browser.isLoading) {
                Button("退出云游戏", systemImage: "rectangle.portrait.and.arrow.right") {
                    browser.close()
                    if isFloatingWindow {
                        floatingWindow.returnToMainWindow()
                    }
                }
                .help("关闭游戏并保留云·原神登录状态")
            }
            if (isFloatingWindow || !floatingWindow.isPresented) && browser.hasWebsiteSession {
                Button { isConfirmingClearLogin = true } label: {
                    Label("清除云·原神登录", systemImage: "person.crop.circle.badge.xmark")
                        .labelStyle(.iconOnly)
                }
                .help("清除云·原神网页登录")
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 48)
    }

    private var gameContent: some View {
        ZStack {
            CloudGameWebView(webView: browser.webView, floatingWindow: floatingWindow, isFloatingWindow: isFloatingWindow)
            if let message = browser.errorMessage {
                ContentUnavailableView {
                    Label("云·原神暂时无法打开", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("重试") {
                        browser.close()
                        open()
                    }
                    Button("在浏览器中打开", action: CloudGameBrowser.openInBrowser)
                }
            } else if browser.isLoading {
                ProgressView("正在加载云·原神…")
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            } else if browser.webView == nil {
                ContentUnavailableView {
                    Label("云游戏已退出", systemImage: "gamecontroller")
                } actions: {
                    Button("打开云·原神", action: open)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct CloudGameWebView: NSViewRepresentable {
    let webView: WKWebView?
    let floatingWindow: CloudGameFloatingWindowController
    let isFloatingWindow: Bool

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ container: NSView, context: Context) {
        guard floatingWindow.isPresented == isFloatingWindow, let webView else {
            container.subviews.forEach { $0.removeFromSuperview() }
            return
        }
        guard webView.superview !== container else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }
}
