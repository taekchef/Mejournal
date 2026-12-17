import AppKit

final class FeedbackEditor: NSTextView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty {
            let hint = NSAttributedString(
                string: "遇到了什么问题，或有什么建议？",
                attributes: [
                    .font: MessageFace.body(15), .foregroundColor: Theme.muted,
                ])
            hint.draw(at: NSPoint(x: 5, y: 5))
        }
    }
}

final class SettingsWindow: NSObject, NSTextViewDelegate, NSTextFieldDelegate, NSWindowDelegate {
    let window: NSWindow
    let picker: IconPicker
    let icons = NSView(frame: NSRect(x: 0, y: 8, width: 442, height: 278))
    let form = NSView(frame: NSRect(x: 0, y: 0, width: 442, height: 286))
    let fields = NSView(frame: NSRect(x: 0, y: 0, width: 442, height: 286))
    let iconTab = PlainButton("应用图标", NSRect(x: 140, y: 301, width: 85, height: 36))
    let feedbackTab = PlainButton("反馈", NSRect(x: 246, y: 301, width: 52, height: 36))
    let send = PlainButton("发送", NSRect(x: 342, y: 25, width: 70, height: 34), size: 14)
    let problem = TopicControl("问题", kind: .type, frame: NSRect(x: 96, y: 193, width: 52, height: 27))
    let suggestion = TopicControl("建议", kind: .type, frame: NSRect(x: 149, y: 193, width: 52, height: 27))
    let related = TopicControl("相关功能（多选）", kind: .list, frame: NSRect(x: 213, y: 192, width: 199, height: 29))
    let list = TopicList()
    var metadata: [String] { [problem, suggestion].filter(\.selected).map(\.title) + list.chosen }
    let titleField = NSTextField(frame: NSRect(x: 94, y: 240, width: 319, height: 25))
    let editor = FeedbackEditor(frame: NSRect(x: 0, y: 0, width: 319, height: 85))
    private let status = label("", font: .systemFont(ofSize: 12), color: Theme.muted, x: 29, y: 31)
    private let titleHint = label(
        "将以你的 GitHub 账号公开发布，不附带日记。",
        font: .systemFont(ofSize: 12), x: 29, y: 52)
    private let publish: GitHubIssues.Publisher
    private var useToken: Bool
    private(set) var sending = false
    private(set) var posted: PostedIssue?
    private(set) var failure: FeedbackError?

    init(
        picker: IconPicker, publish: @escaping GitHubIssues.Publisher = GitHubIssues.publish,
        useToken: Bool = GitHubIssues.cli == nil
    ) {
        self.picker = picker
        self.publish = publish
        self.useToken = useToken
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 442, height: 360),
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "设置"
        window.isRestorable = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.paper
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.tabbingMode = .disallowed
        window.standardWindowButton(.closeButton)?.keyEquivalent = "w"
        window.standardWindowButton(.closeButton)?.keyEquivalentModifierMask = .command
        window.center()
        super.init()
        window.delegate = self
        let view = window.contentView!
        for item in [icons, form, iconTab, feedbackTab] { view.addSubview(item) }
        iconTab.onTap = { [weak self] in self?.select(false) }
        feedbackTab.onTap = { [weak self] in self?.select(true) }
        picker.populate(icons)
        form.addSubview(fields)
        let labelFont = MessageFace.body(14, medium: true)
        fields.addSubview(label("标题", font: labelFont, x: 29, y: 257))
        fields.addSubview(label("内容", font: labelFont, x: 29, y: 157))
        titleField.isBordered = false
        titleField.isBezeled = false
        titleField.drawsBackground = false
        titleField.font = MessageFace.body(15)
        titleField.textColor = Theme.ink
        titleField.focusRingType = .none
        titleField.usesSingleLineMode = true
        titleField.cell?.isScrollable = true
        titleField.placeholderAttributedString = NSAttributedString(
            string: "一句话概括（选填）", attributes: [.font: MessageFace.body(15), .foregroundColor: Theme.muted])
        titleField.setAccessibilityLabel("反馈标题，选填")
        titleField.delegate = self
        fields.addSubview(titleField)
        fields.addSubview(rule(NSRect(x: 30, y: 232, width: 382, height: 1)))
        fields.addSubview(label("分类", font: labelFont, x: 29, y: 207))
        fields.addSubview(label("选填", font: MessageFace.body(11), color: Theme.muted, x: 61, y: 207))
        for item in [problem, suggestion] {
            item.onTap = { [weak self, weak item] in
                guard let self, let item else { return }
                item.selected.toggle()
                (item === self.problem ? self.suggestion : self.problem).selected = false
            }
            fields.addSubview(item)
        }
        related.setAccessibilityLabel("相关功能，可多选")
        related.onTap = { [weak self] in self?.list.show() }
        fields.addSubview(related)
        list.onChange = { [weak self] in
            guard let self else { return }
            let names = self.list.chosen
            let all = names.joined(separator: "、")
            self.related.selected = !names.isEmpty
            self.related.title = names.isEmpty ? "相关功能（多选）" : all.count <= 10 ? all : "已选 \(names.count) 项功能"
            self.related.toolTip = names.isEmpty ? "可选择多个相关功能" : all
            self.related.setAccessibilityLabel("相关功能，可多选 " + all)
        }
        fields.addSubview(rule(NSRect(x: 30, y: 180, width: 382, height: 1)))
        let scroll = NSScrollView(frame: NSRect(x: 91, y: 88, width: 326, height: 85))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        editor.isRichText = false
        editor.drawsBackground = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticDataDetectionEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticLinkDetectionEnabled = false
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = .width
        editor.textContainer?.widthTracksTextView = true
        editor.minSize = NSSize(width: 0, height: scroll.frame.height)
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.font = MessageFace.body(15)
        editor.textColor = Theme.ink
        editor.insertionPointColor = Theme.accent
        editor.textContainerInset = NSSize(width: 0, height: 4)
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = 26
        editor.defaultParagraphStyle = paragraph
        scroll.documentView = editor
        fields.addSubview(scroll)
        editor.allowsUndo = true
        editor.delegate = self
        editor.setAccessibilityLabel("反馈内容，必填")
        titleField.nextKeyView = editor
        editor.nextKeyView = send
        form.addSubview(rule(NSRect(x: 30, y: 78, width: 382, height: 1)))
        form.addSubview(titleHint)
        status.frame = NSRect(x: 29, y: 21, width: 306, height: 19)
        status.lineBreakMode = .byTruncatingTail
        status.allowsEditingTextAttributes = true
        status.isSelectable = true
        form.addSubview(status)
        send.filled = true
        send.font = labelFont
        send.onTap = { [weak self] in self?.submit() }
        form.addSubview(send)
        form.addSubview(list)
        updateControls()
        select(false)
    }
    func present() {
        window.makeKeyAndOrderFront(nil)
        select(false)
    }
    func windowDidResignKey(_ notification: Notification) { list.hide() }
    func select(_ feedback: Bool) {
        list.hide()
        iconTab.font = MessageFace.body(15, medium: !feedback)
        feedbackTab.font = MessageFace.body(15, medium: feedback)
        iconTab.active = !feedback
        iconTab.underlined = !feedback
        feedbackTab.active = feedback
        feedbackTab.underlined = feedback
        icons.isHidden = feedback
        form.isHidden = !feedback
        if feedback && !sending { window.makeFirstResponder(editor) } else { window.makeFirstResponder(nil) }
    }
    func textDidChange(_ notification: Notification) {
        didEdit()
    }

    func controlTextDidChange(_ notification: Notification) {
        didEdit()
    }

    private func didEdit() {
        guard !sending else { return }
        posted = nil
        failure = nil
        updateControls()
    }

    private func updateControls() {
        let hasText = !editor.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let enabled = !sending
        if editor.isEditable != enabled { editor.isEditable = enabled }
        titleField.isEnabled = enabled
        for control in [problem, suggestion, related] { control.isEnabled = enabled }
        editor.needsDisplay = true
        send.isEnabled = enabled && (hasText || posted != nil)
        send.title = sending ? "发送中" : posted != nil ? "查看" : "发送"
        send.setAccessibilityLabel(send.title)
        titleHint.stringValue = "将以你的 GitHub 账号公开发布，不附带日记。"
        status.textColor = Theme.muted
        if let posted {
            titleHint.stringValue = "谢谢你的反馈。"
            status.stringValue = "已发布至 \(GitHubIssues.repository) · Issue #\(posted.number)"
            status.textColor = Theme.accent
        } else if sending {
            status.stringValue = "正在提交到 \(GitHubIssues.repository)…"
        } else if let failure {
            status.stringValue = failure.message
            status.textColor = Theme.red
            if failure == .uncertain {
                let message = NSMutableAttributedString(
                    string: failure.message,
                    attributes: [
                        .font: status.font!, .foregroundColor: Theme.red,
                    ])
                message.addAttribute(
                    .link, value: GitHubIssues.issuesPage,
                    range: (failure.message as NSString).range(of: "查看仓库"))
                status.attributedStringValue = message
            }
        } else {
            let account = useToken ? "发送时输入个人令牌" : "GitHub CLI 当前账号"
            status.stringValue = "\(GitHubIssues.repository)  ·  \(account)"
        }
        status.toolTip = status.stringValue
    }

    private func submit() {
        guard !sending else { return }
        if let posted {
            NSWorkspace.shared.open(posted.url)
            return
        }
        guard !editor.hasMarkedText(),
            (titleField.currentEditor() as? NSTextView)?.hasMarkedText() != true,
            let issue = FeedbackIssue(subject: titleField.stringValue, text: editor.string, topics: metadata)
        else { return }
        list.hide()
        if useToken {
            requestToken(for: issue)
        } else {
            submit(issue, token: nil)
        }
    }

    private func requestToken(for issue: FeedbackIssue) {
        let sheet = NSAlert()
        sheet.messageText = "用你的 GitHub 账号发送"
        sheet.informativeText = "反馈会公开发布到 taekchef/Mejournal。请使用可创建 Issue 的个人访问令牌。令牌仅用于这次发送，不会保存。"
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 310, height: 26))
        field.placeholderString = "GitHub 个人访问令牌"
        field.setAccessibilityLabel("GitHub 个人访问令牌")
        sheet.accessoryView = field
        sheet.addButton(withTitle: "发送")
        sheet.addButton(withTitle: "取消")
        sheet.addButton(withTitle: "管理令牌…")
        sheet.window.initialFirstResponder = field
        sheet.beginSheetModal(for: window) { [weak self] response in
            let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            field.stringValue = ""
            if response == .alertThirdButtonReturn {
                NSWorkspace.shared.open(URL(string: "https://github.com/settings/tokens")!)
            } else if response == .alertFirstButtonReturn {
                guard !value.isEmpty else {
                    self?.failure = .signIn
                    self?.updateControls()
                    return
                }
                self?.submit(issue, token: value)
            }
        }
    }

    private func submit(_ issue: FeedbackIssue, token: String?) {
        guard !sending else { return }
        window.makeFirstResponder(nil)
        sending = true
        failure = nil
        updateControls()
        Task { @MainActor in
            do {
                let result = try await publish(issue, token)
                posted = result
                titleField.stringValue = ""
                editor.string = ""
                problem.selected = false
                suggestion.selected = false
                list.clear()
                window.undoManager?.removeAllActions()
            } catch {
                let error = error as? FeedbackError ?? .uncertain
                failure = error
                if error == .signIn || error == .denied { useToken = true }
            }
            sending = false
            updateControls()
            if !form.isHidden && window.isKeyWindow {
                window.makeFirstResponder(editor)
            }
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:))
            || commandSelector == #selector(NSResponder.insertTab(_:))
        {
            window.makeFirstResponder(editor)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            window.performClose(nil)
            return true
        }
        return false
    }
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            window.performClose(nil)
            return true
        }
        if commandSelector == #selector(NSResponder.insertBacktab(_:)) {
            window.makeFirstResponder(titleField)
            return true
        }
        if commandSelector == #selector(NSResponder.insertTab(_:)) {
            window.selectNextKeyView(nil)
            return true
        }
        return false
    }
}
