import AppKit
import ApplicationServices
import Carbon.HIToolbox
import NaturalLanguage

struct CapturedSelection {
    let text: String
    let context: String?
    let sourceApp: String?
}

/// 读取当前前台 App 中选中的文本以及它周围的一段上下文。
/// 优先用 Accessibility API（不污染剪贴板），失败时模拟 ⌘C 兜底。
enum SelectionCapture {

    static func capture(contextRadius: Int = 500) -> CapturedSelection? {
        let runningApp = NSWorkspace.shared.frontmostApplication
        let frontApp = runningApp?.localizedName
        // 注意：系统级 AXUIElement 的 kAXFocusedUIElement 在较新 macOS 上常返回 -25204，
        // 因此直接对前台 App 的 AX 元素取焦点控件。
        let appElement = runningApp.map { AXUIElementCreateApplication($0.processIdentifier) }
        var focused = appElement.flatMap { element($0, kAXFocusedUIElementAttribute as String) }
            ?? element(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as String)

        var selected: String?
        var context: String?

        if let focused {
            selected = selectedText(from: focused)
            context = contextAroundSelection(in: focused, radius: contextRadius)
        }

        // Chromium / Electron 类应用（Chrome、VS Code 等）默认不暴露完整无障碍树，
        // 请求开启 AXEnhancedUserInterface 后再试一次，以拿到选中文本或上下文。
        if let appElement,
           selected == nil || (selected?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
            if AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) == .success {
                usleep(80_000)
                if let again = element(appElement, kAXFocusedUIElementAttribute as String) {
                    let s2 = selectedText(from: again)
                    if let s2, !s2.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        focused = again
                        selected = s2
                        context = contextAroundSelection(in: again, radius: contextRadius)
                    }
                }
            }
        }

        if selected == nil || selected?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
            if AXIsProcessTrusted() {
                selected = copySelectionViaCmdC()
            }
        }

        guard let raw = selected?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }

        let cleaned = raw.count > 4000 ? String(raw.prefix(4000)) : raw

        // 通过剪贴板兜底拿到的文本，如果前面没拿到上下文，再试一次树遍历
        if context == nil, let focused {
            context = contextByTreeWalk(around: cleaned, from: focused, radius: contextRadius)
        }

        // 某些编辑器（Winc 等）的文本区不暴露 AXValue，无法直接读取前后文本：
        // 临时用 Option+Shift+方向键扩展选区 → 读取 AXSelectedText → 还原原选区，
        // 从而拿到选中词周围的上下文。
        if context == nil, let focused {
            context = contextByKeyboardExpansion(in: focused, fallbackSelection: cleaned)
        }

        // 选中的本身就是句子/段落时，把它自己当作上下文
        if context == nil && looksLikeSentence(cleaned) {
            context = cleaned
        }

        return CapturedSelection(text: cleaned, context: context, sourceApp: frontApp)
    }

    private static func looksLikeSentence(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.contains("\n") { return true }
        if t.count > 80 { return true }
        return t.split(separator: " ").count > 6
    }

    // MARK: - Accessibility helpers

    private static func element(_ parent: AXUIElement, _ attr: String) -> AXUIElement? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(parent, attr as CFString, &value) == .success,
              let v = value else { return nil }
        guard CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    private static func string(_ el: AXUIElement, _ attr: String) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &value) == .success,
              let v = value else { return nil }
        if let s = v as? String { return s }
        if let a = v as? NSAttributedString { return a.string }
        return nil
    }

    private static func role(of el: AXUIElement) -> String {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &value) == .success,
              let r = value as? String else { return "" }
        return r
    }

    private static func selectedRange(_ el: AXUIElement) -> CFRange? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let v = value else { return nil }
        guard CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        let axValue = v as! AXValue
        var range = CFRange(location: 0, length: 0)
        guard AXValueGetValue(axValue, .cfRange, &range), range.length > 0 else { return nil }
        return range
    }

    private static func selectedText(from el: AXUIElement) -> String? {
        if let s = string(el, kAXSelectedTextAttribute as String),
           !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return s
        }
        // 有些控件不暴露 AXSelectedText，但可以通过 AXValue + 选中范围截取
        if let value = string(el, kAXValueAttribute as String), let range = selectedRange(el) {
            let ns = value as NSString
            if range.location >= 0, range.location + range.length <= ns.length {
                return ns.substring(with: NSRange(location: range.location, length: range.length))
            }
        }
        return nil
    }

    /// 读取获得焦点的文本控件（或向上几层父元素）的完整文本，围绕选中范围截取上下文。
    private static func contextAroundSelection(in el: AXUIElement, radius: Int) -> String? {
        var current: AXUIElement? = el
        for _ in 0..<5 {
            guard let cur = current else { break }
            if let value = string(cur, kAXValueAttribute as String),
               value.count <= 2_000_000,
               let range = selectedRange(cur) {
                let ns = value as NSString
                if range.location >= 0, range.location + range.length <= ns.length {
                    let start = max(0, range.location - radius)
                    let end = min(ns.length, range.location + range.length + radius)
                    let window = ns.substring(with: NSRange(location: start, length: end - start))
                    let selectionOffset = range.location - start
                    return narrowToSentence(
                        window: window,
                        selectionUTF16Offset: selectionOffset,
                        selectionLength: range.length
                    )
                }
            }
            current = element(cur, kAXParentAttribute as String)
        }
        return nil
    }

    private static func narrowToSentence(window: String, selectionUTF16Offset: Int, selectionLength: Int) -> String? {
        let trimmed = window.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count <= 420 {
            return collapseWhitespace(trimmed)
        }

        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = window
        var ranges: [Range<String.Index>] = []
        tokenizer.enumerateTokens(in: window.startIndex..<window.endIndex) { r, _ in
            ranges.append(r)
            return true
        }
        guard !ranges.isEmpty else {
            let collapsed = collapseWhitespace(trimmed)
            return collapsed.count > 600 ? String(collapsed.prefix(600)) + "…" : collapsed
        }

        let utf16 = window.utf16
        let clampedOffset = min(max(selectionUTF16Offset, 0), max(utf16.count - 1, 0))
        let utf16Index = utf16.index(utf16.startIndex, offsetBy: clampedOffset)
        let targetIndex = String.Index(utf16Index, within: window) ?? window.startIndex

        var target = 0
        for (i, r) in ranges.enumerated() {
            if r.contains(targetIndex) {
                target = i
                break
            }
        }
        let lower = max(0, target - 1)
        let upper = min(ranges.count - 1, target + 1)
        let joined = ranges[lower...upper].map { String(window[$0]) }.joined(separator: " ")
        let cleaned = collapseWhitespace(joined)
        return cleaned.count > 700 ? String(cleaned.prefix(700)) + "…" : cleaned
    }

    /// 有些 App（尤其是浏览器页面）拿不到 AXValue，退而遍历窗口里的文本节点，找包含选中词的节点及相邻节点。
    private static func contextByTreeWalk(around selection: String, from focused: AXUIElement, radius: Int) -> String? {
        let needle = collapseWhitespace(selection)
        guard needle.count >= 1 else { return nil }
        let needleLower = needle.lowercased()

        let root: AXUIElement = enclosingWindow(of: focused) ?? focused

        var texts: [String] = []
        var matchIndex: Int?
        var visited = 0
        let deadline = Date().addingTimeInterval(0.35)

        func visit(_ el: AXUIElement, _ depth: Int) {
            if visited > 2500 || Date() > deadline || texts.count > 400 { return }
            visited += 1
            let r = role(of: el)
            let textRoles: Set<String> = ["AXStaticText", "AXHeading", "AXTextArea", "AXTextField", "AXLink"]
            if textRoles.contains(r),
               let s = string(el, kAXValueAttribute as String) ?? string(el, kAXTitleAttribute as String),
               !s.isEmpty, s.count < 6000 {
                if matchIndex == nil, s.count < 2000, s.lowercased().contains(needleLower) {
                    matchIndex = texts.count
                }
                texts.append(s)
            }
            if depth >= 14 { return }
            var childrenValue: AnyObject?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &childrenValue) == .success,
               let children = childrenValue as? [AXUIElement] {
                for c in children { visit(c, depth + 1) }
            }
        }
        visit(root, 0)

        if let mi = matchIndex {
            let lower = max(0, mi - 3)
            let upper = min(texts.count - 1, mi + 3)
            let joined = collapseWhitespace(texts[lower...upper].joined(separator: " "))
            return joined.count > 800 ? String(joined.prefix(800)) + "…" : joined
        }

        // 节点文本太长（>2000）没被记为 match，再单独截取一次
        for s in texts where s.count >= 2000 {
            guard let r = s.lowercased().range(of: needleLower) else { continue }
            let ns = s as NSString
            let loc = s.utf16.distance(from: s.utf16.startIndex, to: r.lowerBound)
            let start = max(0, loc - radius)
            let end = min(ns.length, loc + needle.utf16.count + radius)
            if start < end {
                let window = ns.substring(with: NSRange(location: start, length: end - start))
                return narrowToSentence(window: window, selectionUTF16Offset: loc - start, selectionLength: needle.utf16.count)
            }
        }
        return nil
    }

    /// 适用于不暴露 AXValue 的可编辑文本区（如 Winc）：通过键盘分别向右、向左扩展选区抓取上下文，
    /// 每次读完立即把选区还原，最后回到用户原来的选区。
    private static func contextByKeyboardExpansion(in el: AXUIElement, fallbackSelection: String) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let roleName = role(of: el)
        guard roleName == "AXTextArea" || roleName == "AXTextField" else { return nil }
        if string(el, kAXValueAttribute as String) != nil { return nil }
        guard let orig = selectedRange(el), orig.length > 0, orig.length < 500 else { return nil }
        let origText = string(el, kAXSelectedTextAttribute as String) ?? fallbackSelection
        guard !origText.isEmpty else { return nil }

        // 1) 向右扩展：选区起点不变并包含原选中文本
        let rightSteps = 12
        for _ in 0..<rightSteps {
            postArrowKey(UInt16(kVK_RightArrow), flags: [.maskAlternate, .maskShift])
        }
        usleep(150_000)
        var rightText = string(el, kAXSelectedTextAttribute as String) ?? ""
        if let r = selectedRange(el), r.location != orig.location || r.length <= orig.length {
            rightText = ""
        }
        // 还原：Left 折叠到选区起点 → Shift+Right 选回原长度
        postArrowKey(UInt16(kVK_LeftArrow), flags: [])
        usleep(70_000)
        for _ in 0..<min(orig.length, 200) {
            postArrowKey(UInt16(kVK_RightArrow), flags: [.maskShift])
        }
        usleep(70_000)

        // 2) 向左扩展：先折叠为光标到原起点，再向左按词选择
        let leftSteps = 6
        postArrowKey(UInt16(kVK_LeftArrow), flags: [])
        usleep(100_000)
        for _ in 0..<leftSteps {
            postArrowKey(UInt16(kVK_LeftArrow), flags: [.maskAlternate, .maskShift])
        }
        usleep(150_000)
        var leftText = string(el, kAXSelectedTextAttribute as String) ?? ""
        if let r = selectedRange(el), r.location >= orig.location || r.location + r.length > orig.location {
            leftText = ""
        }
        // 还原：Right 折叠到选区终点（即原起点）→ Shift+Right 选回原选区
        postArrowKey(UInt16(kVK_RightArrow), flags: [])
        usleep(70_000)
        for _ in 0..<min(orig.length, 200) {
            postArrowKey(UInt16(kVK_RightArrow), flags: [.maskShift])
        }
        usleep(60_000)

        if leftText.isEmpty && rightText.isEmpty { return nil }
        if rightText.isEmpty { rightText = origText }

        let window = leftText + rightText
        let offset = leftText.utf16.count
        // 代码编辑器/文档编辑器里，整行通常就是最好的上下文；行太短时退回按句截取。
        if let line = lineContaining(window: window, selectionUTF16Offset: offset, selectionLength: orig.length) {
            return line
        }
        return narrowToSentence(
            window: window,
            selectionUTF16Offset: offset,
            selectionLength: orig.length
        )
    }

    private static func lineContaining(window: String, selectionUTF16Offset: Int, selectionLength: Int) -> String? {
        let ns = window as NSString
        guard ns.length > 0 else { return nil }
        let start = max(0, min(selectionUTF16Offset, ns.length - 1))
        let end = max(start, min(selectionUTF16Offset + selectionLength, ns.length))
        let before = ns.substring(to: start)
        let after = ns.substring(from: end)
        let prefix = before.components(separatedBy: "\n").last ?? before
        let suffix = after.components(separatedBy: "\n").first ?? after
        let selected = ns.substring(with: NSRange(location: start, length: end - start))
        var line = (prefix + selected + suffix).trimmingCharacters(in: .whitespacesAndNewlines)
        line = collapseWhitespace(line)
        guard line.count >= 12 else { return nil }
        if line.count > 500 { return String(line.prefix(500)) + "…" }
        return line
    }

    private static func postArrowKey(_ keyCode: UInt16, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        down?.flags = flags
        down?.post(tap: .cghidEventTap)
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        up?.flags = flags
        up?.post(tap: .cghidEventTap)
        usleep(6_000)
    }

    private static func enclosingWindow(of el: AXUIElement) -> AXUIElement? {
        var current: AXUIElement? = el
        for _ in 0..<10 {
            guard let cur = current else { break }
            if role(of: cur) == "AXWindow" { return cur }
            current = element(cur, kAXParentAttribute as String)
        }
        return nil
    }

    private static func collapseWhitespace(_ s: String) -> String {
        s.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// 模拟 ⌘C 读取选中文本，并在之后恢复原来的剪贴板内容。
    private static func copySelectionViaCmdC() -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let pb = NSPasteboard.general

        // 快照原剪贴板
        let savedItems: [[NSPasteboard.PasteboardType: Data]] = (pb.pasteboardItems ?? []).map { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types {
                if let data = item.data(forType: t) { dict[t] = data }
            }
            return dict
        }
        let savedString = pb.string(forType: .string)
        let beforeChange = pb.changeCount

        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: UInt16(kVK_ANSI_C), keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: UInt16(kVK_ANSI_C), keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
        usleep(140_000)

        let changed = pb.changeCount != beforeChange
        let copied = changed ? pb.string(forType: .string) : nil

        if changed {
            // 恢复原剪贴板
            pb.clearContents()
            if savedItems.isEmpty {
                if let s = savedString { pb.setString(s, forType: .string) }
            } else {
                let items: [NSPasteboardItem] = savedItems.map { dict in
                    let item = NSPasteboardItem()
                    for (t, data) in dict { item.setData(data, forType: t) }
                    return item
                }
                pb.writeObjects(items)
            }
        }

        guard let copied, !copied.isEmpty else { return nil }
        return copied
    }
}
