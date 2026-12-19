import SwiftUI
import HaloKit
import HaloShared

/// Lists built-in and custom patterns; custom ones can be edited step by step or made from Morse text.
struct PatternSettings: View {
    @Bindable private var model = AppModel.shared
    @State private var selection: String?
    @State private var morseText = ""

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    listSection("Built in", Pattern.builtIns)
                    listSection("Yours", model.settings.customPatterns)
                    if model.settings.customPatterns.isEmpty {
                        Text("None yet. Press + or duplicate a built-in pattern.")
                            .font(.system(size: 11.5)).foregroundStyle(Palette.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 10)
                    }
                }
                .padding(8)
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button { add(Pattern(name: uniqueName("My pattern"), steps: [.init(on: true, hold: 0.3), .init(on: false, hold: 0.3)], repeats: 2)) } label: { Image(systemName: "plus") }
                        .help("New pattern")
                    Button { duplicate() } label: { Image(systemName: "plus.square.on.square") }
                        .help("Duplicate")
                        .disabled(selectedPattern == nil)
                    Button { delete() } label: { Image(systemName: "minus") }
                        .help("Delete")
                        .disabled(customIndex == nil)
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(8)
            }
            .frame(width: 210)
            .background(Palette.sidebar.opacity(0.6))
            Rectangle().fill(Palette.line).frame(width: 1)

            VStack(alignment: .leading, spacing: 12) {
                if let index = customIndex {
                    PatternDetail(pattern: customBinding(index), onRename: { selection = $0 })
                } else if let pattern = selectedPattern {
                    PatternPreview(pattern: pattern)
                    Text("Built-in patterns can't be changed. Duplicate one to edit it.").font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    Spacer()
                } else {
                    Text("Select a pattern").foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Divider().overlay(Palette.line)
                HStack {
                    TextField("Text for Morse code", text: $morseText).textFieldStyle(.roundedBorder)
                    Button("Play") { model.play(Morse.pattern(for: morseText)) }.buttonStyle(SecondaryButtonStyle()).fixedSize().disabled(morseText.isEmpty)
                    Button("Save as pattern") {
                        var p = Morse.pattern(for: morseText)
                        p.name = uniqueName("Morse: \(morseText)")
                        add(p)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .fixedSize()
                    .disabled(morseText.isEmpty)
                }
                if !morseText.isEmpty { Text(Morse.code(for: morseText)).font(.system(size: 12, design: .monospaced)).foregroundStyle(Palette.secondary) }
            }
            .padding()
            .frame(minWidth: 320)
        }
        .onAppear { if selection == nil { selection = Pattern.builtIns.first?.name } }
    }

    @ViewBuilder
    private func listSection(_ title: String, _ patterns: [Pattern]) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.tertiary)
            .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 2)
        ForEach(patterns) { pattern in
            let selected = selection == pattern.name
            Button { selection = pattern.name } label: {
                Text(pattern.name)
                    .lineLimit(1)
                    .foregroundStyle(selected ? Palette.text : Color(hex: 0xC9CED6))
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .background(selected ? Palette.accent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    /// Bounds-checked, so a row deleted mid-update can't crash the view.
    private func customBinding(_ index: Int) -> Binding<Pattern> {
        Binding(
            get: { model.settings.customPatterns.indices.contains(index) ? model.settings.customPatterns[index] : Pattern(name: "", steps: []) },
            set: { if model.settings.customPatterns.indices.contains(index) { model.settings.customPatterns[index] = $0 } }
        )
    }

    private var selectedPattern: Pattern? { selection.flatMap { model.settings.pattern(named: $0) } }
    private var customIndex: Int? { model.settings.customPatterns.firstIndex { $0.name == selection } }

    private func uniqueName(_ base: String) -> String {
        var name = base
        var n = 2
        while model.settings.pattern(named: name) != nil { name = "\(base) \(n)"; n += 1 }
        return name
    }

    private func add(_ pattern: Pattern) {
        model.settings.customPatterns.append(pattern)
        selection = pattern.name
    }

    private func duplicate() {
        guard var p = selectedPattern else { return }
        p.name = uniqueName(p.name + " copy")
        add(p)
    }

    private func delete() {
        guard let i = customIndex else { return }
        model.settings.customPatterns.remove(at: i)
        selection = nil
    }
}

private struct PatternDetail: View {
    @Binding var pattern: Pattern
    let onRename: (String) -> Void
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Name", text: $name)
                    .onSubmit { commitName() }
                    .onAppear { name = pattern.name }
                    .onChange(of: pattern.name) { _, new in name = new }
                Stepper(pattern.repeats == 0 ? "Loops" : "Plays \(pattern.repeats)×", value: $pattern.repeats, in: 0...20)
                    .help("0 loops until stopped (calls only)")
            }
            PatternPreview(pattern: pattern)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Array(pattern.steps.indices), id: \.self) { i in
                        StepRow(step: stepBinding(i)) {
                            if pattern.steps.indices.contains(i) { pattern.steps.remove(at: i) }
                        }
                    }
                }
            }
            HStack {
                Button("Add on") { pattern.steps.append(.init(on: true, hold: 0.2)) }
                Button("Add off") { pattern.steps.append(.init(on: false, hold: 0.2)) }
                Spacer()
            }
            .controlSize(.small)
        }
    }

    private func stepBinding(_ i: Int) -> Binding<Pattern.Step> {
        Binding(
            get: { pattern.steps.indices.contains(i) ? pattern.steps[i] : .init(on: false, hold: 0) },
            set: { if pattern.steps.indices.contains(i) { pattern.steps[i] = $0 } }
        )
    }

    private func commitName() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, AppModel.shared.settings.pattern(named: trimmed) == nil || trimmed == pattern.name else { name = pattern.name; return }
        pattern.name = trimmed
        onRename(trimmed)
    }
}

private struct StepRow: View {
    @Binding var step: Pattern.Step
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Picker("", selection: $step.on) {
                Text("On").tag(true)
                Text("Off").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 80)
            LabeledField(label: "hold", value: $step.hold)
            LabeledField(label: "fade", value: $step.fade)
            if step.on {
                LabeledField(label: "level", value: Binding(get: { step.level ?? 1 }, set: { step.level = $0 >= 0.999 ? nil : max(0, min(1, $0)) }))
            }
            Spacer()
            Button(action: onDelete) { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Remove step")
        }
    }
}

private struct LabeledField: View {
    let label: String
    @Binding var value: Double

    var body: some View {
        HStack(spacing: 2) {
            TextField(label, value: $value, format: .number.precision(.fractionLength(0...2)))
                .frame(width: 44)
                .multilineTextAlignment(.trailing)
            Text(label == "level" ? "" : "s").font(.caption).foregroundStyle(.secondary)
        }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A timeline of the pattern and a button to play it on the logo.
struct PatternPreview: View {
    let pattern: Pattern

    var body: some View {
        HStack(spacing: 10) {
            Canvas { context, size in
                let total = max(pattern.cycleDuration, 0.01)
                var x = 0.0
                for step in pattern.steps {
                    let w = size.width * step.hold / total
                    let h = step.on ? size.height * (step.level ?? 1) : size.height * 0.08
                    let rect = CGRect(x: x, y: size.height - h, width: max(1, w - 1), height: h)
                    context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(step.on ? Palette.glow : Palette.tertiary.opacity(0.35)))
                    x += w
                }
            }
            .frame(height: 36)
            .accessibilityLabel("Pattern timeline, \(pattern.steps.count) steps")
            Button {
                AppModel.shared.play(pattern)
            } label: { Image(systemName: "play.fill") }
            .help("Play on the logo")
        }
        Text(String(format: "%.1f s per cycle", pattern.cycleDuration) + (pattern.repeats == 0 ? ", loops" : " × \(pattern.repeats)"))
            .font(.system(size: 12)).foregroundStyle(Palette.secondary)
    }
}
