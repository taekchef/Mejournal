import AppKit

extension Journal {
    // MARK: - Selection

    func selectionChanged() {
        if editor.isEditable {
            if editor.selectedRange().length > 0 && !editor.hasMarkedText() && composing == nil && !isCalendarOpen {
                formatBar.style = editor.currentStyle()
                formatBar.isHidden = false
                placeFormatBar()
            } else {
                formatBar.isHidden = true
            }
        }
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

    private var canAnnotate: Bool {
        !isCalendarOpen && composing == nil && !editor.hasMarkedText() && text.length > 0
    }

    /// The whole passage remains the target while crossing the blank end of its row,
    /// the space between columns, and the button. Moving to another line retargets it.
    func hovered(at point: NSPoint?) {
        guard canAnnotate, editor.selectedRange().length == 0 else { return }
        var line: Int?
        if let point {
            let local = editor.convert(point, from: page.document)
            if !noteTrigger.isHidden, local.x >= editor.bounds.maxX,
               point.x <= noteTrigger.frame.maxX + 5,
               abs(point.y - noteTrigger.frame.midY) <= Face.lineHeight / 2 + 5 { return }
            if let start = editor.lineStart(at: local) {
                let block = (editor.string as NSString).paragraphRange(for: NSRange(location: start, length: 0))
                if editor.passage(in: block) != nil { line = start }
            }
        }
        guard hoveredLine != line else { return }
        hoveredLine = line
        updateNoteTrigger()
    }

    private func updateNoteTrigger() {
        guard canAnnotate else {
            noteTrigger.isHidden = true
            return
        }
        let selection = editor.selectedRange()
        let location: Int?
        if selection.length > 0 {
            hoveredLine = nil
            location = editor.passage(in: selection).map { NSMaxRange($0) - 1 }
        } else {
            location = hoveredLine
        }
        guard let location, let line = editor.lineRect(forCharacterAt: location) else {
            noteTrigger.isHidden = true
            return
        }
        let row = editor.convert(line, to: page.document)
        let right = editor.convert(editor.bounds, to: page.document).maxX
        let gap = page.notes.frame.minX + (page.lines.isHidden ? 0 : NotesPanel.inset) - right
        let width = min(52, gap - 2)
        noteTrigger.frame = NSRect(x: right + min(10, (gap - width) / 2), y: row.midY - 14,
                                   width: width, height: 28)
        noteTrigger.isHidden = false
    }

    func startNote() {
        guard canAnnotate else { return }
        let selection = editor.selectedRange()
        let span = editor.passage(in: selection)
        guard let location = span?.location ?? hoveredLine,
              let paragraph = editor.paragraphIndex(at: location) else { return }
        var note = Note(paragraph: paragraph, text: "", date: today.iso)
        if let span {
            let base = (editor.string as NSString).paragraphRange(for: span).location
            note.start = span.location - base
            note.end = NSMaxRange(span) - base
        }
        guard editor.noteRange(note) != nil else { return }
        hoveredLine = nil
        formatBar.isHidden = true
        editor.breakUndoCoalescing()
        notes.append(note)
        composing = notes.count - 1
        if let span { editor.setSelectedRange(NSRange(location: NSMaxRange(span), length: 0)) }
        renderNotes()
    }

    private func commitNote() {
        guard let index = composing, let composer = page.notes.cards[safe: index] as? NoteComposer else { return }
        let text = composer.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        composing = nil
        notes[index].text = text
        flush()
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
        flush()
        renderNotes()
    }

    // MARK: - Laying out the margin

    func renderNotes() {
        hoveredLine = nil
        noteTrigger.isHidden = true
        page.lines.emphasized = composing
        noteRanges = notes.map(editor.noteRange)
        updateMargin()
        var cards: [NoteRow] = []
        for (index, note) in notes.enumerated() {
            let dateText = Day(iso: note.date)?.shortTitle(relativeTo: day) ?? note.date
            if index == composing {
                let composer = NoteComposer(draft: note.text, dateText: dateText)
                composer.onConfirm = { [weak self] in self?.commitNote() }
                composer.onCancel = { [weak self] in self?.cancelComposition() }
                composer.onResize = { [weak self] in self?.page.layoutNow() }
                cards.append(composer)
            } else {
                let card = NoteCard(note: note, dateText: dateText)
                if composing == nil {
                    card.onEdit = { [weak self] in self?.editNote(index) }
                    card.onDelete = { [weak self] in self?.deleteNote(index) }
                }
                card.onEmphasis = { [weak self] active in
                    guard let self, self.composing == nil else { return }
                    self.page.lines.emphasized = active ? index : nil
                }
                cards.append(card)
            }
        }
        page.notes.setCards(cards)
        decorate()
        page.layoutNow()
        focusPage()
        if let composing, let composer = page.notes.cards[safe: composing] as? NoteComposer {
            composer.scrollToVisible(composer.bounds)
        }
    }

    /// Called after the text has wrapped at the current width. All coordinates below
    /// belong to the same document, so scrolling cannot separate a card from its line.
    func layoutNotes() {
        updateNoteTrigger()
        guard !isCalendarOpen, page.notes.cards.count == noteRanges.count,
              !noteRanges.isEmpty else {
            editor.noteHighlights = []
            page.lines.segments = []
            return
        }
        var marks: [NSRect] = []
        let starts: [NSPoint?] = noteRanges.map { range in
            guard let range else { return nil }
            let rects = editor.noteRects(for: range)
            marks.append(contentsOf: rects)
            guard let last = rects.last, let line = editor.lineRect(forCharacterAt: NSMaxRange(range) - 1) else { return nil }
            // When the selection stops mid-sentence, run beneath the following characters.
            let moreWords = line.maxX > last.maxX + 1
            let point = NSPoint(x: last.maxX + (moreWords ? 0 : 4), y: moreWords ? last.maxY : last.midY)
            return editor.convert(point, to: page.document)
        }
        editor.noteHighlights = marks
        guard !page.lines.isHidden else { page.lines.segments = []; return }
        let ends = page.notes.place(anchors: starts)
        let bendX = editor.convert(editor.bounds, to: page.document).maxX + 4
        page.lines.segments = starts.indices.compactMap { index in
            guard let from = starts[index] else { return nil }
            let to = page.notes.convert(ends[index], to: page.document)
            return NotesLinesView.Segment(index: index, from: from, to: to, bendX: bendX)
        }
    }

    // MARK: - Things that float over the page

    func positionOverlays() {
        notice.reposition()
        if !formatBar.isHidden { placeFormatBar() }
    }
}

extension Journal: NSTextStorageDelegate {
    /// TextKit supplies the changed range in the new text, including paste and undo.
    /// Track the actual edit so repeated words never jump to the first matching sentence.
    func textStorage(_ storage: NSTextStorage, willProcessEditing mask: NSTextStorageEditActions,
                     range edit: NSRange, changeInLength delta: Int) {
        guard mask.contains(.editedCharacters), !noteRanges.isEmpty else { return }
        let oldEnd = NSMaxRange(edit) - delta
        let body = storage.string as NSString
        for i in noteRanges.indices {
            guard let old = noteRanges[i] else { continue }
            let wholeParagraph = notes[i].start == nil
            if edit.location > NSMaxRange(old) || (edit.location == NSMaxRange(old) && !wholeParagraph) { continue }
            let original = notes[i]
            // Removing an edge or splitting a whole paragraph loses information the
            // inverse edit alone cannot reconstruct. Keep it in the same undo group.
            let clipsEdge = edit.location < NSMaxRange(old) && oldEnd > old.location &&
                (edit.location <= old.location || oldEnd >= NSMaxRange(old))
            let splitsBlock = wholeParagraph && edit.location > old.location &&
                edit.location < NSMaxRange(old) && body.rangeOfCharacter(from: .newlines, range: edit).location != NSNotFound
            if clipsEdge || splitsBlock, let undo = editor.undoManager, !undo.isUndoing, undo.isUndoRegistrationEnabled {
                undo.registerUndo(withTarget: self) { journal in
                    guard let current = journal.notes[safe: i], current.date == original.date,
                          current.text == original.text else { return }
                    journal.anchorsToRestore[i] = original
                }
            }
            let start: Int, end: Int
            if oldEnd <= old.location {
                start = old.location + delta
                end = NSMaxRange(old) + delta
            } else {
                // Insertions at either edge of a selection don't extend it. Replacing
                // its exact text does keep the note on the replacement.
                start = old.location < edit.location ? old.location :
                    (old.location == edit.location ? edit.location : NSMaxRange(edit))
                end = NSMaxRange(old) >= oldEnd ? NSMaxRange(old) + delta : edit.location
            }
            guard end > start, let span = editor.passage(in: NSRange(location: start, length: end - start)),
                  let paragraph = editor.paragraphIndex(at: span.location) else {
                // Never move a deleted quote to unrelated words, or throw away the note.
                notes[i].start = 0
                notes[i].end = 0
                noteRanges[i] = nil
                continue
            }
            let block = body.paragraphRange(for: NSRange(location: span.location, length: 0))
            notes[i].paragraph = paragraph
            if wholeParagraph && NSMaxRange(span) <= NSMaxRange(block) {
                noteRanges[i] = editor.passage(in: block)
            } else {
                notes[i].start = span.location - block.location
                notes[i].end = NSMaxRange(span) - block.location
                noteRanges[i] = span
            }
        }
    }

    /// TextKit can coalesce several deletions. Restore their original ranges once
    /// the entire edit is undone and the characters exist again.
    @objc func restoreNoteAnchors(_ notification: Notification) {
        guard !anchorsToRestore.isEmpty, notification.object as? UndoManager === editor.undoManager else { return }
        for (i, note) in anchorsToRestore {
            notes[i] = note
            noteRanges[i] = editor.noteRange(note)
        }
        anchorsToRestore.removeAll()
        page.needsLayout = true
    }
}
