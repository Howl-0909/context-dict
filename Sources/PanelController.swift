import AppKit
import SwiftUI

struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blending
    }
}

final class LookupPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

@MainActor
final class PanelController {
    static let shared = PanelController()

    let viewModel = LookupViewModel()
    private var panel: LookupPanel?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private let panelSize = NSSize(width: 480, height: 500)

    private func makePanelIfNeeded() -> LookupPanel {
        if let panel { return panel }
        let p = LookupPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        // 高于 Dock（Dock 位于 kCGDockWindowLevel = 20），这样弹窗不会被 Dock 盖住
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)))
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = true
        p.animationBehavior = .utilityWindow
        p.isReleasedWhenClosed = false
        p.onCancel = { [weak self] in self?.hide() }

        let root = PopupView(viewModel: viewModel)
            .frame(width: panelSize.width, height: panelSize.height)
        let hosting = NSHostingView(rootView: root)
        hosting.wantsLayer = true
        p.contentView = hosting
        panel = p
        return p
    }

    func show(term: String, context: String?, sourceApp: String?) {
        let p = makePanelIfNeeded()
        viewModel.lookup(term: term, context: context, sourceApp: sourceApp)
        present(p)
    }

    func showHistory(_ item: HistoryItem) {
        let p = makePanelIfNeeded()
        viewModel.showCached(
            term: item.term,
            context: item.context,
            sourceApp: item.sourceApp,
            answer: item.answer
        )
        present(p)
    }

    func showMessage(_ title: String, _ body: String) {
        let p = makePanelIfNeeded()
        viewModel.showMessage(title: title, body: body)
        present(p)
    }

    private func present(_ p: LookupPanel) {
        position(p)
        p.makeKeyAndOrderFront(nil)
        p.orderFrontRegardless()
        installMonitors()
    }

    private func position(_ p: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            p.center()
            return
        }
        let margin: CGFloat = 12
        var x = mouse.x - 24
        var y = mouse.y - panelSize.height - 14
        if y < visible.minY + margin {
            y = mouse.y + 18
        }
        x = max(visible.minX + margin, min(x, visible.maxX - panelSize.width - margin))
        y = max(visible.minY + margin, min(y, visible.maxY - panelSize.height - margin))
        p.setFrameOrigin(NSPoint(x: x, y: y))
    }

    func hide() {
        viewModel.cancel()
        viewModel.showAppleTranslation = false
        panel?.orderOut(nil)
        removeMonitors()
    }

    private func installMonitors() {
        removeMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async {
                Task { @MainActor in self?.hide() }
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 { // Esc
                Task { @MainActor in self?.hide() }
                return nil
            }
            return event
        }
    }

    private func removeMonitors() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
    }
}
