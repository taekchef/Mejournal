import SwiftUI

final class WidgetPreferences: ObservableObject {
    private static let key = "MejournalWidgetColors"
    private static let styleKey = "MejournalWidgetEntryStyle"
    private let defaults: UserDefaults
    @Published private(set) var colors: WidgetColors
    @Published var entryStyle: WidgetEntryStyle {
        didSet {
            guard entryStyle != oldValue else { return }
            defaults.set(entryStyle.rawValue, forKey: Self.styleKey)
            onChange?()
        }
    }
    var onChange: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        entryStyle = defaults.string(forKey: Self.styleKey).flatMap(WidgetEntryStyle.init(rawValue:)) ?? .titlePage
        colors = defaults.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode(WidgetColors.self, from: $0)
        } ?? WidgetColors()
    }

    func set(_ rgb: Int?, for target: JournalWidget?) {
        var next = colors
        next.set(rgb, for: target)
        guard next != colors else { return }
        colors = next
        if next == WidgetColors() { defaults.removeObject(forKey: Self.key) }
        else { defaults.set(try? JSONEncoder().encode(next), forKey: Self.key) }
        onChange?()
    }
}

struct WidgetSettings: View {
    @ObservedObject var preferences: WidgetPreferences
    @State private var target: JournalWidget?
    @State private var editing = false
    @State private var custom = 0x337875
    @State private var hex = "337875"
    @FocusState private var typing: Bool

    private var selection: [Int] {
        JournalWidget.allCases.filter { target == nil || $0 == target }.map { preferences.colors[$0] }
    }

    private var customSelection: Int? {
        guard let value = selection.first, selection.allSatisfy({ $0 == value }),
              !WidgetColors.presets.contains(where: { $0.rgb == value }) else { return nil }
        return value
    }

    private func showSelection() {
        typing = false
        editing = false
        if let value = customSelection { edit(value) }
    }

    private func color(_ rgb: Int) -> Color {
        Color(.sRGB, red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255,
              blue: Double(rgb & 255) / 255)
    }

    private func choose(_ value: Int?) {
        typing = false
        editing = false
        preferences.set(value, for: target)
    }

    private func edit(_ value: Int) {
        custom = value
        hex = String(format: "%06X", value)
        editing = true
    }

    private var pickerColor: Binding<Color> {
        Binding(get: { color(custom) }, set: { chosen in
            guard let c = NSColor(chosen).usingColorSpace(.sRGB) else { return }
            func channel(_ n: CGFloat) -> Int { min(255, max(0, Int((255 * n).rounded()))) }
            let value = channel(c.redComponent) << 16 | channel(c.greenComponent) << 8 | channel(c.blueComponent)
            edit(value)
            preferences.set(value, for: target)
        })
    }

    private func swatch<S: ShapeStyle>(_ fill: S, _ name: String, selected: Bool,
                                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 9) {
                Circle().fill(fill).frame(width: 28, height: 28)
                    .overlay(Circle().strokeBorder(.primary.opacity(0.12), lineWidth: 0.7))
                    .overlay(Circle().stroke(selected ? Color(nsColor: Theme.ink) : Color.clear, lineWidth: 1.5).padding(-4))
                Text(verbatim: name).font(.system(size: 12, weight: selected ? .medium : .regular))
                    .foregroundColor(Color(nsColor: selected ? Theme.ink : Theme.muted))
                    .lineLimit(1).minimumScaleFactor(0.72)
            }
            .padding(.top, 6)
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        VStack(spacing: 15) {
            HStack {
                Text(verbatim: tr("widget.style")).font(.headline).foregroundColor(Color(nsColor: Theme.ink))
                Spacer()
                Picker(tr("widget.style"), selection: $preferences.entryStyle) {
                    ForEach(WidgetEntryStyle.allCases, id: \.self) { style in
                        Text(verbatim: style.title).tag(style)
                    }
                }
                .labelsHidden().pickerStyle(.menu).fixedSize()
            }
            Divider()
            HStack {
                Text(verbatim: tr("widget.accent")).font(.headline).foregroundColor(Color(nsColor: Theme.ink))
                Spacer()
                let original = selection.allSatisfy { $0 == WidgetColors.defaultAccent } && !editing
                Button { choose(nil) } label: {
                    Text(verbatim: tr("widget.original")).foregroundColor(Color(nsColor: Theme.accent))
                        .padding(.horizontal, 10).frame(height: 24)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(original)
            }
            Picker(tr("widget.accent"), selection: $target) {
                Text(verbatim: tr("widget.all")).tag(nil as JournalWidget?)
                ForEach(JournalWidget.allCases, id: \.self) { kind in
                    Text(verbatim: kind.title).tag(Optional(kind))
                }
            }
            .labelsHidden().pickerStyle(.segmented)
            .onChange(of: target) { _ in showSelection() }
            HStack(spacing: 3) {
                ForEach(WidgetColors.presets, id: \.rgb) { item in
                    swatch(color(item.rgb), tr("widget." + item.name),
                           selected: !editing && selection.allSatisfy { $0 == item.rgb }) { choose(item.rgb) }
                }
                let hues = [0xCE6B67, 0xDDA350, 0xA3B95B, 0x58A88D, 0x5799C1, 0x7660A2, 0xBE73A8, 0xCE6B67]
                let rainbow = AngularGradient(colors: hues.map(color), center: .center)
                let active = editing || customSelection != nil
                swatch(active ? AnyShapeStyle(color(custom)) : AnyShapeStyle(rainbow),
                       tr("widget.custom"), selected: active) {
                    if editing { typing = false; editing = false }
                    else {
                        edit(custom)
                        preferences.set(custom, for: target)
                    }
                }
            }
            HStack {
                if editing {
                    ColorPicker(tr("widget.custom"), selection: pickerColor, supportsOpacity: false)
                        .fixedSize()
                    Spacer()
                    Text("#").foregroundColor(.secondary)
                    TextField("RRGGBB", text: $hex)
                        .font(.system(.body, design: .monospaced))
                        .foregroundColor(WidgetColors.parse(hex) == nil ? .red : .primary)
                        .frame(width: 87).focused($typing)
                        .onChange(of: hex) { text in
                            guard typing, let value = WidgetColors.parse(text) else { return }
                            custom = value
                            preferences.set(value, for: target)
                        }
                        .onSubmit { typing = false }
                        .onChange(of: typing) { active in
                            if !active { hex = String(format: "%06X", custom) }
                        }
                }
            }.frame(height: 28)
        }.frame(width: 365).frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear(perform: showSelection)
    }
}
