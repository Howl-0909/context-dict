import AppKit
import ApplicationServices
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let hotKey = HotKey()

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = SettingsStore.shared
        _ = HistoryStore.shared

        hotKey.onPressed = { [weak self] in
            self?.handleHotKey()
        }
        hotKey.register(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(optionKey))

        // 仅用于本机调试/截图验证：--demo 显示一次示例弹窗（不会调用真实 API）
        if CommandLine.arguments.contains("--demo") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                PanelController.shared.show(
                    term: "context",
                    context: "The translator should consider the surrounding context, because a word can mean very different things in different sentences.",
                    sourceApp: "Safari"
                )
            }
        }
        if CommandLine.arguments.contains("--settings-demo") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                SettingsWindowController.shared.show()
            }
        }
    }

    @MainActor @objc static func triggerLookup() {
        (NSApp.delegate as? AppDelegate)?.handleHotKey()
    }

    func handleHotKey() {
        if !AXIsProcessTrusted() {
            // 直接弹出系统自带的辅助功能授权弹窗（不要用自绘面板盖住它），
            // 用户点「打开系统设置」后开启 ContextDict（语境词典）的开关即可。
            PanelController.shared.hide()
            requestAccessibilityPermission()
            return
        }

        let radius = SettingsStore.shared.contextRadius
        let captured = SelectionCapture.capture(contextRadius: radius)
        if let cap = captured, !cap.text.isEmpty {
            PanelController.shared.show(term: cap.text, context: cap.context, sourceApp: cap.sourceApp)
            return
        }

        // 没有选中文本时，如果剪贴板里有文本就查剪贴板
        if let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !clip.isEmpty, clip.count <= 3000 {
            PanelController.shared.show(term: clip, context: nil, sourceApp: "剪贴板")
            return
        }

        PanelController.shared.showMessage(
            "未检测到选中的文本",
            "请先在网页、代码编辑器或文档中选中要查询的英文（单词、短语或句子），再按 ⌥D。也可以先在菜单栏图标的菜单中查询剪贴板内容。"
        )
    }

    func lookupClipboard() {
        if let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !clip.isEmpty {
            let term = clip.count > 4000 ? String(clip.prefix(4000)) : clip
            PanelController.shared.show(term: term, context: nil, sourceApp: "剪贴板")
        } else {
            PanelController.shared.showMessage("剪贴板为空", "先复制一段英文，再使用菜单中的「查询剪贴板」。")
        }
    }
}
