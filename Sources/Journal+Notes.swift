import AppKit

extension Journal {
    // MARK: - Selection

    func selectionChanged() {
        if editor.isEditable {
            if editor.selectedRange().length > 0 {
                formatBar.style = editor.currentStyle()
                formatBar.isHidden = false
                placeFormatBar()
            } else {
                formatBar.isHidden = true
            }
        }
        updateNoteTrigger()
    }

    func hovered(_ index: Int?) {
        hoveredParagraph = index
        updateNoteTrigger()
    }

    func format(_ action: FormatBar.Action) {
        switch action {
        case .bold: editor.toggle(\.bold)
        case .underline: editor.toggle(\.underline)
        case .strike: editor.toggle(\.strike)
        case .ink: editor.setInk(red: false)
        case .red: editor.setInk(red: true)
        }
        formatBar.style = editor.currentStyle()
    }

    func bold() { format(.bold) }
    func italic() { editor.toggle(\.italic) }
    func underline() { format(.underline) }
    func strike() { format(.strike) }
    func ink() { format(.ink) }
    func redInk() { format(.red) }

    private func placeFormatBar() {
        guard let manager = editor.layoutManager, let container = editor.textContainer else { return }
        let selection = editor.selectedRange()
        guard selection.length > 0, selection.location < editor.string.utf16.count else { return }
        manager.ensureLayout(forCharacterRange: selection)
        let glyphs = manager.glyphRange(forCharacterRange: selection, actualCharacterRange: nil)
        let line = manager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let covered = manager.boundingRect(forGlyphRange: glyphs, in: container)
        let left = sheet.textLeft
        let right = left + editor.frame.width
        let x = min(max(left + covered.midX - FormatBar.size.width / 2, left), right - FormatBar.size.width)
        // The bar floats just over the first line of the selection. Where that would reach the
        // date, it takes the room between the date and the words instead, covering nothing.
        let floor = max(sheet.textTop - FormatBar.size.height, page.scroll.contentView.bounds.minY)
        let y = max(floor, editor.frame.minY + line.minY - FormatBar.size.height - 8)
        formatBar.frame.origin = NSPoint(x: x.rounded(.down), y: y.rounded(.down))
    }

    // MARK: - "+ 批注"

    /// The button sits in the margin beside the passage it will hang on.
    private func updateNoteTrigger() {
        guard !editor.isEditable, composing == nil, !editor.string.isEmpty else {
            noteTrigger.isHidden = true
            return
        }
        let selection = editor.selectedRange()
        var line: NSRect?
        if selection.length > 0 {
            line = editor.lineRect(forCharacterAt: selection.location)
        } else if let hovered = hoveredParagraph {
            line = editor.rect(paragraph: hovered)
        }
        guard let line = line else {
            noteTrigger.isHidden = true
            return
        }
        let size = noteTrigger.intrinsicContentSize
        let onScreen = editor.convert(line, to: page)
        let scrolled = page.notes.scroll.contentView.bounds.origin.y
        noteTrigger.frame = NSRect(x: 16, y: (onScreen.minY - 3 + scrolled).rounded(.down),
                                   width: ceil(size.width), height: ceil(size.height))
        noteTrigger.isHidden = false
    }

    func startNote() {
        let selection = editor.selectedRange()
        var note = Note(paragraph: 0, text: "", date: today.iso)
        if selection.length > 0, let paragraph = editor.paragraphIndex(at: selection.location) {
            note.paragraph = paragraph
            let range = (editor.string as NSString).paragraphRange(for: selection)
            if NSMaxRange(selection) <= NSMaxRange(range) {
                note.start = selection.location - range.location
                note.end = NSMaxRange(selection) - range.location
            }
        } else if let hovered = hoveredParagraph {
            note.paragraph = hovered
        } else {
            return
        }
        notes.append(note)
        composing = notes.count - 1
        noteTrigger.isHidden = true
        renderNotes()
    }

    private func commitNote() {
        guard let index = composing, let composer = page.notes.cards[safe: index] as? NoteComposer else { return }
        let text = composer.value.trimmingCharacters(in: .whitespacesAndNewlines)
        composing = nil
        if text.isEmpty {
            notes.remove(at: index)
        } else {
            notes[index].text = text
        }
        persistNotes()
        renderNotes()
    }

    func cancelComposition() {
        guard let index = composing else { return }
        composing = nil
        if notes[safe: index]?.text.isEmpty == true { notes.remove(at: index) }
        renderNotes()
    }

    func editNote(_ index: Int) {
        guard notes.indices.contains(index) else { return }
        composing = index
        renderNotes()
    }

    func deleteNote(_ index: Int) {
        guard notes.indices.contains(index) else { return }
        notes.remove(at: index)
        persistNotes()
        renderNotes()
    }

    private func persistNotes() {
        guard var updated = entry else { return }
        updated.notes = notes
        do {
            try store.write(updated)
            entry = updated
            index.update(updated, for: day)
        } catch {
            onError?(error)
        }
    }

    // MARK: - Laying out the margin

    func renderNotes() {
        guard !editor.isEditable else {
            page.notes.setCards([])
            noteAnchors = []
            redrawOverlays()
            return
        }
        var cards: [NSView] = []
        var anchors: [CGFloat?] = []
        for (index, note) in notes.enumerated() {
            let passage = editor.rect(paragraph: note.paragraph, start: note.start, end: note.end)
            anchors.append(passage.map { editor.frame.minY + $0.minY })
            if index == composing {
                let composer = NoteComposer(draft: note.text)
                composer.onConfirm = { [weak self] in self?.commitNote() }
                composer.onCancel = { [weak self] in self?.cancelComposition() }
                composer.onResize = { [weak self] in self?.relayoutNotes() }
                cards.append(composer)
            } else {
                let writtenOn = Day(iso: note.date)
                let card = NoteCard(note: note, dateText: writtenOn?.shortTitle(relativeTo: day) ?? note.date)
                card.onEdit = { [weak self] in self?.editNote(index) }
                card.onDelete = { [weak self] in self?.deleteNote(index) }
                cards.append(card)
            }
        }
        page.notes.setCards(cards)
        noteAnchors = anchors
        relayoutNotes()
        decorate()
        if let composing = composing, let composer = page.notes.cards[safe: composing] as? NoteComposer {
            composer.focus()
        }
    }

    private func relayoutNotes() {
        page.notes.place(anchors: noteAnchors)
        redrawOverlays()
    }

    /// Ties each note to its passage with a line, from where both are on screen right now.
    func redrawOverlays() {
        guard !editor.isEditable, !notes.isEmpty else {
            page.lines.segments = []
            return
        }
        var segments: [(NSPoint, NSPoint)] = []
        for (index, note) in notes.enumerated() {
            guard let passage = editor.rect(paragraph: note.paragraph, start: note.start, end: note.end),
                  let card = page.notes.cards[safe: index] else { continue }
            let text = editor.convert(passage, to: page)
            let margin = card.convert(card.bounds, to: page)
            segments.append((NSPoint(x: text.maxX + 3, y: text.minY + Face.lineHeight / 2),
                             NSPoint(x: margin.minX - 4, y: margin.minY + 9)))
        }
        page.lines.segments = segments
    }

    /// Where a note's passage is in the text, so it can be tinted.
    func noteRange(_ note: Note) -> NSRange? {
        let ns = editor.string as NSString
        var location = 0
        for _ in 0..<note.paragraph {
            guard location < ns.length else { return nil }
            location = NSMaxRange(ns.paragraphRange(for: NSRange(location: location, length: 0)))
        }
        guard location <= ns.length else { return nil }
        let paragraph = ns.paragraphRange(for: NSRange(location: location, length: 0))
        let length = paragraph.length > 0 && ns.character(at: NSMaxRange(paragraph) - 1) == 10 ? paragraph.length - 1 : paragraph.length
        if let start = note.start, let end = note.end {
            let from = min(start, length), to = min(max(end, from), length)
            return NSRange(location: paragraph.location + from, length: to - from)
        }
        return NSRange(location: paragraph.location, length: length)
    }

    // MARK: - Things that float over the page

    func positionOverlays() {
        notice.reposition()
        if !formatBar.isHidden { placeFormatBar() }
    }
}
