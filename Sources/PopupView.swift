import SwiftUI
import AppKit
import ApplicationServices
import Translation

struct PopupView: View {
    @ObservedObject var viewModel: LookupViewModel

    private let accentPink = Color(red: 1.0, green: 0.45, blue: 0.66)

    var body: some View {
        ZStack {
            VisualEffectView(material: .hudWindow, blending: .behindWindow)
                .ignoresSafeArea()
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.28))
            content
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .translationPresentation(
            isPresented: $viewModel.showAppleTranslation,
            text: viewModel.appleTranslationText ?? viewModel.term
        )
    }

    @ViewBuilder
    private var content: some View {
        if let title = viewModel.messageTitle {
            messageView(title: title, body: viewModel.messageBody ?? "")
        } else {
            VStack(spacing: 0) {
                header
                Divider().opacity(0.3)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        resultBody
                        if let ctx = viewModel.context, !ctx.isEmpty, ctx != viewModel.term {
                            contextSection(ctx)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider().opacity(0.3)
                footer
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.term)
                    .font(.system(size: viewModel.isSentenceMode ? 16 : 23, weight: .bold, design: .rounded))
                    .lineLimit(viewModel.isSentenceMode ? 3 : 2)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if let p = viewModel.displayPhonetic, !viewModel.isSentenceMode, !p.isEmpty {
                        Text(formatPhonetic(p))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let app = viewModel.sourceApp, !app.isEmpty {
                        Label(app, systemImage: "macwindow")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 4)
            Button {
                SettingsWindowController.shared.show()
                PanelController.shared.hide()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14))
                    .padding(3)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("设置（API Key、模型等）")

            Button {
                PanelController.shared.hide()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16))
                    .padding(2)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("关闭 (Esc)")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private func formatPhonetic(_ p: String) -> String {
        let t = p.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.contains("BrE") || t.contains("AmE") || t.hasPrefix("/") || t.hasPrefix("[") {
            return t
        }
        return "/\(t)/"
    }

    // MARK: - Result body

    @ViewBuilder
    private var resultBody: some View {
        if let exp = viewModel.explanation {
            explanationView(exp)
            if let dict = viewModel.dictionary {
                dictionaryDisclosure(dict)
            }
        } else if viewModel.isLoading {
            loadingView
            if let dict = viewModel.dictionary {
                dictionaryDisclosure(dict)
            }
        } else {
            if let err = viewModel.llmError {
                errorView(err)
            }
            if let dict = viewModel.dictionary {
                dictionarySection(dict)
            } else if viewModel.dictionarySearched && !viewModel.isSentenceMode {
                Text("系统词典中没有找到该词条。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func explanationView(_ exp: Explanation) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !exp.brief.isEmpty {
                Text(exp.brief)
                    .font(.system(size: 15, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !exp.sentence.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(highlighted(exp.sentence, term: viewModel.term))
                        .font(.system(size: 15))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if !exp.sentenceTranslation.isEmpty {
                        Text(exp.sentenceTranslation)
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if !exp.contextMeaning.isEmpty || !exp.contextExplanation.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if !exp.contextMeaning.isEmpty {
                        Text(exp.contextMeaning)
                            .font(.system(size: 17, weight: .bold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !exp.contextExplanation.isEmpty {
                        Text(exp.contextExplanation)
                            .font(.system(size: 14))
                            .foregroundStyle(.primary.opacity(0.82))
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func highlighted(_ sentence: String, term: String) -> AttributedString {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !viewModel.isSentenceMode, trimmed.count <= 40 else {
            return AttributedString(sentence)
        }
        let ns = sentence as NSString
        let found = ns.range(of: trimmed, options: [.caseInsensitive])
        guard found.location != NSNotFound else { return AttributedString(sentence) }
        let before = ns.substring(to: found.location)
        let match = ns.substring(with: found)
        let after = ns.substring(from: found.location + found.length)
        var result = AttributedString(before)
        var mid = AttributedString(match)
        mid.foregroundColor = accentPink
        result += mid
        result += AttributedString(after)
        return result
    }

    private var loadingView: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("正在解析当前语境…")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    private func errorView(_ err: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(err)
                .font(.system(size: 12.5))
                .foregroundStyle(.orange)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("打开设置") {
                    SettingsWindowController.shared.show()
                    PanelController.shared.hide()
                }
                if viewModel.hasAPIConfig && !viewModel.isLoading {
                    Button("重试") { viewModel.regenerate() }
                }
                Button("系统翻译") {
                    viewModel.appleTranslationText = viewModel.term
                    viewModel.showAppleTranslation = true
                }
            }
            .controlSize(.small)
        }
    }

    // MARK: - Dictionary

    private func sectionHeader(icon: String, title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
            Text(title).font(.system(size: 11, weight: .semibold)).tracking(0.3)
            Spacer()
        }
        .foregroundStyle(.secondary)
    }

    private func dictionaryDisclosure(_ entry: DictionaryEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.showDictionaryExpanded.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: viewModel.showDictionaryExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                    Text("系统词典释义")
                        .font(.system(size: 11, weight: .semibold))
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            if viewModel.showDictionaryExpanded {
                Text(entry.body)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 2)
    }

    private func dictionarySection(_ entry: DictionaryEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionHeader(icon: "text.book.closed", title: "系统词典 · 离线")
            Text(entry.body)
                .font(.system(size: 13))
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Context

    private func contextSection(_ ctx: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "text.quote").font(.system(size: 11, weight: .semibold))
                Text("上下文").font(.system(size: 11, weight: .semibold)).tracking(0.3)
                Spacer()
                if ctx.count > 80 {
                    Button(viewModel.showFullContext ? "收起" : "展开") {
                        withAnimation(.easeInOut(duration: 0.15)) { viewModel.showFullContext.toggle() }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.secondary)

            Text(ctx)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineSpacing(2)
                .lineLimit(viewModel.showFullContext ? nil : 2)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(viewModel.plainTextForCopy, forType: .string)
            } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
            Button {
                let text = (viewModel.context?.isEmpty == false) ? viewModel.context! : viewModel.term
                viewModel.appleTranslationText = text
                viewModel.showAppleTranslation = true
            } label: {
                Label("系统翻译", systemImage: "character.bubble")
            }
            if viewModel.hasAPIConfig && !viewModel.isLoading && viewModel.messageTitle == nil && viewModel.explanation != nil {
                Button {
                    viewModel.regenerate()
                } label: {
                    Label("重新生成", systemImage: "arrow.clockwise")
                }
            }
            Spacer()
            Text("Esc 关闭 · ⌥D 查询")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Message view

    private func messageView(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(title).font(.system(size: 18, weight: .bold))
                Spacer()
                Button {
                    PanelController.shared.hide()
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 16))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            Text(body)
                .font(.system(size: 13.5))
                .lineSpacing(4)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if title.contains("权限") {
                    Button("打开辅助功能设置") { openAccessibilitySettings() }
                }
                Button("打开应用设置") {
                    SettingsWindowController.shared.show()
                    PanelController.shared.hide()
                }
                Spacer()
            }
            .controlSize(.small)
        }
        .padding(18)
    }
}

func openAccessibilitySettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
        NSWorkspace.shared.open(url)
    }
}

func requestAccessibilityPermission() {
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(opts)
}
