import SwiftUI
import AppKit

@main
struct ContextDictApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var history = HistoryStore.shared

    var body: some Scene {
        MenuBarExtra {
            Button("查询选中内容（⌥D）") {
                AppDelegate.triggerLookup()
            }
            Button("查询剪贴板") {
                appDelegate.lookupClipboard()
            }
            Divider()
            Menu("最近查询") {
                if history.items.isEmpty {
                    Text("暂无记录")
                } else {
                    ForEach(Array(history.items.prefix(15))) { item in
                        Button("\(shortTerm(item.term))  ·  \(item.date.formatted(date: .omitted, time: .shortened))") {
                            PanelController.shared.showHistory(item)
                        }
                    }
                }
            }
            Divider()
            Button("设置…") {
                SettingsWindowController.shared.show()
            }
            Divider()
            Button("退出语境词典") {
                NSApp.terminate(nil)
            }
        } label: {
            Image(systemName: "text.book.closed")
        }
        .menuBarExtraStyle(.menu)
    }

    private func shortTerm(_ term: String) -> String {
        let single = term.replacingOccurrences(of: "\n", with: " ")
        return single.count > 28 ? String(single.prefix(28)) + "…" : single
    }
}
