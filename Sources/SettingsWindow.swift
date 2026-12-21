import AppKit
import SwiftUI

final class FeedbackEditor: NSTextView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty {
            let hint = NSAttributedString(
                string: tr("bodyHint"),
                attributes: [
                    .font: MessageFace.body(15), .foregroundColor: Theme.muted,
                ])
            hint.draw(in: bounds.insetBy(dx: 5, dy: 5))
        }
    }
}

final class SettingsWindow: NSObject, NSTextViewDelegate, NSTextFieldDelegate, NSWindowDelegate {
    let window: NSWindow
    let picker: IconPicker
    let icons = NSView(frame: NSRect(x: 0, y: 8, width: 442, height: 278))
    let form = NSView(frame: NSRect(x: 0, y: 0, width: 442, height: 286))
    let fields = NSView(frame: NSRect(x: 0, y: 0, width: 442, height: 286))
    enum Tab { case icons, widgets, feedback }
    let iconTab = PlainButton(tr("icon"), NSRect(x: 24, y: 301, width: 131, height: 36))
    let widgetTab = PlainButton(tr("widget.settings"), NSRect(x: 155, y: 301, width: 132, height: 36))
    let feedbackTab = PlainButton(tr("feedback"), NSRect(x: 287, y: 301, width: 131, height: 36))
    private let widgetPreferences: WidgetPreferences
    private var widgets: NSHostingView<WidgetSettings>?
    let send = PlainButton(tr("send"), NSRect(x: 324, y: 22, width: 88, height: 34), size: 14)
    let problem = TopicControl(tr("problem"), kind: .type, frame: NSRect(x: 96, y: 193, width: 74, height: 27))
    let suggestion = TopicControl(tr("idea"), kind: .type, frame: NSRect(x: 171, y: 193, width: 74, height: 27))
    let related = TopicControl(tr("related"), kind: .list, frame: NSRect(x: 249, y: 192, width: 163, height: 29))
    let list = TopicList()
    var metadata: [String] { [problem, suggestion].filter(\.selected).map(\.title) + list.chosen }
    let titleField = NSTextField(frame: NSRect(x: 94, y: 240, width: 319, height: 25))
    let editor = FeedbackEditor(frame: NSRect(x: 0, y: 0, width: 319, height: 85))
    private let status = label("", font: .systemFont(ofSize: 12), color: Theme.muted, x: 29, y: 31)
    private let titleHint = label(
        tr("public"),
        font: .systemFont(ofSize: 12), x: 29, y: 52)
    private let publish: GitHubIssues.Publisher
    private var useToken: Bool
    private(set) var sending = false
    private(set) var posted: PostedIssue?
    private(set) var failure: FeedbackError?

    init(
        picker: IconPicker, widgetPreferences: WidgetPreferences = WidgetPreferences(),
        publish: @escaping GitHubIssues.Publisher = GitHubIssues.publish,
        useToken: Bool = GitHubIssues.cli == nil
    ) {
        self.picker = picker
        self.widgetPreferences = widgetPreferences
        self.publish = publish
        self.useToken = useToken
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 442, height: 360),
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = tr("settings")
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
        for item in [icons, form, iconTab, widgetTab, feedbackTab] { view.addSubview(item) }
        iconTab.onTap = { [weak self] in self?.select(.icons) }
        widgetTab.onTap = { [weak self] in self?.select(.widgets) }
        feedbackTab.onTap = { [weak self] in self?.select(.feedback) }
        picker.populate(icons)
        form.addSubview(fields)
        let labelFont = MessageFace.body(14, medium: true)
        fields.addSubview(label(tr("subject"), font: labelFont, x: 29, y: 257))
        fields.addSubview(label(tr("message"), font: labelFont, x: 29, y: 157))
        titleField.isBordered = false
        titleField.isBezeled = false
        titleField.drawsBackground = false
        titleField.font = MessageFace.body(15)
        titleField.textColor = Theme.ink
        titleField.focusRingType = .none
        titleField.usesSingleLineMode = true
        titleField.cell?.isScrollable = true
        titleField.placeholderAttributedString = NSAttributedString(
            string: tr("subjectHint"), attributes: [.font: MessageFace.body(15), .foregroundColor: Theme.muted])
        titleField.setAccessibilityLabel(tr("subjectLabel"))
        titleField.delegate = self
        fields.addSubview(titleField)
        fields.addSubview(rule(NSRect(x: 30, y: 232, width: 382, height: 1)))
        fields.addSubview(label(tr("category"), font: labelFont, x: 29, y: 214))
        fields.addSubview(label(tr("optional"), font: MessageFace.body(11), color: Theme.muted, x: 29, y: 196))
        for item in [problem, suggestion] {
            item.onTap = { [weak self, weak item] in
                guard let self, let item else { return }
                item.selected.toggle()
                (item === self.problem ? self.suggestion : self.problem).selected = false
            }
            fields.addSubview(item)
        }
        related.setAccessibilityLabel(tr("chooseTopics"))
        related.onTap = { [weak self] in self?.list.show() }
        fields.addSubview(related)
        list.onChange = { [weak self] in
            guard let self else { return }
            let names = self.list.chosen
            let all = ListFormatter.localizedString(byJoining: names)
            self.related.selected = !names.isEmpty
            let fits = (all as NSString).size(withAttributes: [.font: self.related.font!]).width <= self.related.bounds.width - 23
            self.related.title = names.isEmpty ? tr("related") : fits ? all : tr("selected", String(names.count))
            self.related.toolTip = names.isEmpty ? tr("chooseTopics") : all
            self.related.setAccessibilityLabel(tr("chooseTopics") + " " + all)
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
        editor.setAccessibilityLabel(tr("bodyLabel"))
        titleField.nextKeyView = editor
        editor.nextKeyView = send
        form.addSubview(rule(NSRect(x: 30, y: 78, width: 382, height: 1)))
        titleHint.frame = NSRect(x: 29, y: 40, width: 287, height: 32)
        status.frame = NSRect(x: 29, y: 6, width: 287, height: 32)
        for hint in [titleHint, status] {
            hint.usesSingleLineMode = false
            hint.lineBreakMode = .byWordWrapping
            hint.maximumNumberOfLines = 2
        }
        form.addSubview(titleHint)
        status.allowsEditingTextAttributes = true
        status.isSelectable = true
        form.addSubview(status)
        send.filled = true
        send.font = labelFont
        send.onTap = { [weak self] in self?.submit() }
        form.addSubview(send)
        form.addSubview(list)
        updateControls()
        select(.icons)
    }
    func present() {
        window.makeKeyAndOrderFront(nil)
        select(.icons)
    }
    func windowDidResignKey(_ notification: Notification) { list.hide() }
    func select(_ tab: Tab) {
        list.hide()
        for (button, item) in [(iconTab, Tab.icons), (widgetTab, .widgets), (feedbackTab, .feedback)] {
            button.active = item == tab
            button.underlined = item == tab
            button.font = MessageFace.body(15, medium: item == tab)
            while let font = button.font, font.pointSize > 11,
                  (button.title as NSString).size(withAttributes: [.font: font]).width > button.frame.width - 6 {
                button.font = MessageFace.body(font.pointSize - 1, medium: item == tab)
            }
        }
        icons.isHidden = tab != .icons
        form.isHidden = tab != .feedback
        if tab == .widgets, widgets == nil {
            let host = NSHostingView(rootView: WidgetSettings(preferences: widgetPreferences))
            host.frame = form.frame
            window.contentView?.addSubview(host)
            widgets = host
        }
        widgets?.isHidden = tab != .widgets
        if tab == .feedback && !sending { window.makeFirstResponder(editor) } else { window.makeFirstResponder(nil) }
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
        send.title = sending ? tr("sending") : posted != nil ? tr("view") : tr("send")
        send.setAccessibilityLabel(send.title)
        titleHint.stringValue = tr("public")
        status.textColor = Theme.muted
        if let posted {
            titleHint.stringValue = tr("postedThanks")
            status.stringValue = tr("submitted", GitHubIssues.repository, String(posted.number))
            status.textColor = Theme.accent
        } else if sending {
            status.stringValue = tr("submitting", GitHubIssues.repository)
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
                    range: NSRange(location: 0, length: message.length))
                status.attributedStringValue = message
            }
        } else {
            let account = useToken ? tr("enterWhenSending") : tr("cli")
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
        sheet.messageText = tr("tokenTitle")
        sheet.informativeText = tr("tokenInfo")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 310, height: 26))
        field.placeholderString = tr("token")
        field.setAccessibilityLabel(tr("token"))
        sheet.accessoryView = field
        sheet.addButton(withTitle: tr("send"))
        sheet.addButton(withTitle: tr("cancel"))
        sheet.addButton(withTitle: tr("manage"))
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
