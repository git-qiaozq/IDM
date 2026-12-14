import AppKit

/// 关闭最后一个普通窗口后只驻留菜单栏。隐藏、最小化和临时面板不改变驻留方式。
@MainActor
final class DockVisibility: NSObject {
    func start() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(closing), name: NSWindow.willCloseNotification, object: nil)
        center.addObserver(self, selector: #selector(opened), name: NSWindow.didBecomeMainNotification, object: nil)
    }

    func stop() {
        NotificationCenter.default.removeObserver(self)
    }

    static func isAppWindow(_ window: NSWindow) -> Bool {
        !(window is NSPanel) && window.sheetParent == nil && window.styleMask.contains(.closable)
    }

    static func showInDock() {
        if NSApp.activationPolicy() == .accessory {
            NSApp.setActivationPolicy(.regular)
        }
    }

    @objc private func opened(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, Self.isAppWindow(window) else { return }
        Self.showInDock()
    }

    @objc private func closing(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, Self.isAppWindow(window) else { return }
        // willClose 发出时窗口仍在列表中，等 AppKit 完成关闭后再检查，包括同一轮新开的窗口。
        DispatchQueue.main.async {
            guard NSApp.activationPolicy() == .regular,
                  !NSApp.windows.contains(where: { Self.isAppWindow($0) && ($0.isVisible || $0.isMiniaturized) })
            else { return }
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
