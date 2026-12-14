// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// Build or edit an own training. The interval graph on top updates live with every change.
struct WorkoutEditorView: View {
    let original: TrainingProgram?
    let onSave: (TrainingProgram) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var steps: [EditableStep]
    @State private var expanded: UUID?
    /// Own state instead of `EditButton`: the stock button in a section header flickered in and out of
    /// edit mode in a loop (Albert, 14.12.2026).
    @State private var editMode: EditMode = .inactive

    init(original: TrainingProgram?, onSave: @escaping (TrainingProgram) -> Void) {
        self.original = original
        self.onSave = onSave
        _name = State(initialValue: original?.name ?? "")
        _steps = State(initialValue: original?.steps.map(EditableStep.init) ?? [
            EditableStep(name: String(localized: "Einfahren"), seconds: 300, kind: .resistance, value: 0),
            EditableStep(name: String(localized: "Hart"), seconds: 60, kind: .resistance, value: 6),
            EditableStep(name: String(localized: "Locker"), seconds: 120, kind: .resistance, value: -2),
            EditableStep(name: String(localized: "Ausfahren"), seconds: 300, kind: .resistance, value: -3),
        ])
    }

    private var program: TrainingProgram {
        TrainingProgram(id: original?.id ?? CustomWorkouts.newID(),
                        name: name.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "Mein Training") : name,
                        detail: String(localized: "\(steps.count) Abschnitte"), steps: steps.map(\.step))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        if !steps.isEmpty {
                            IntervalGraph(program: program, stepIndex: 0, stepRemaining: steps[0].seconds)
                                .frame(height: 64)
                                .animation(.snappy, value: steps)
                        }
                        Text("\(program.totalSeconds / 60) min · \(steps.count) Abschnitte")
                            .font(.caption).foregroundStyle(Theme.dim)
                    }
                    .padding(.vertical, 6)
                    TextField("Name", text: $name)
                        .font(.system(size: 20, weight: .bold))
                }

                Section {
                    ForEach($steps) { $step in
                        StepEditorRow(step: $step, isExpanded: expanded == step.id) {
                            withAnimation(.snappy) { expanded = expanded == step.id ? nil : step.id }
                        }
                        .swipeActions(edge: .leading) {
                            Button("Duplizieren", systemImage: "plus.square.on.square") { duplicate(step) }.tint(Theme.speed)
                        }
                    }
                    .onDelete { steps.remove(atOffsets: $0) }
                    .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
                } header: {
                    HStack {
                        Text("Abschnitte")
                        Spacer()
                        Button(editMode.isEditing ? "Fertig" : "Bearbeiten") {
                            expanded = nil
                            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                        }
                        .font(.caption.bold())
                    }
                }

                Section {
                    HStack(spacing: 10) {
                        quickAdd("Hart", EditableStep(name: String(localized: "Hart"), seconds: 60, kind: .resistance, value: 6), Theme.zones[5])
                        quickAdd("Locker", EditableStep(name: String(localized: "Locker"), seconds: 120, kind: .resistance, value: -2), Theme.zones[1])
                        quickAdd("Auto-Watt", EditableStep(name: String(localized: "Schwelle"), seconds: 300, kind: .ftp, value: 95), Theme.accent)
                        quickAdd("Frei", EditableStep(name: String(localized: "Frei"), seconds: 300, kind: .free, value: 0), .white)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .environment(\.editMode, $editMode)
            .navigationTitle(original == nil ? Text("Neues Training") : Text("Training bearbeiten"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { onSave(program); dismiss() }.disabled(steps.isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: steps.count)
    }

    private func quickAdd(_ title: LocalizedStringKey, _ step: EditableStep, _ color: Color) -> some View {
        Button {
            withAnimation(.snappy) {
                var s = step
                s.id = UUID()
                steps.append(s)
                expanded = s.id
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "plus").font(.system(size: 11, weight: .heavy))
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
            }
                .font(Theme.label(14))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(color, in: Capsule())
        }
    }

    private func duplicate(_ step: EditableStep) {
        guard let i = steps.firstIndex(of: step) else { return }
        var copy = step
        copy.id = UUID()
        withAnimation(.snappy) { steps.insert(copy, at: i + 1) }
    }
}

/// One step: summary line, tap to expand name, duration and intensity controls.
private struct StepEditorRow: View {
    @Binding var step: EditableStep
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    Capsule().fill(step.color).frame(width: 6, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.name.isEmpty ? String(localized: "Abschnitt") : step.name).font(.system(size: 16, weight: .semibold))
                        Text(step.summary).font(.caption).foregroundStyle(Theme.dim)
                    }
                    Spacer()
                    Text(ProgramRunner.format(step.seconds)).font(Theme.number(20)).monospacedDigit()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                TextField("Name", text: $step.name)
                Stepper(value: $step.seconds, in: 15...3600, step: step.seconds < 120 ? 15 : 60) {
                    LabeledContent("Dauer", value: ProgramRunner.format(step.seconds))
                }
                Picker("Art", selection: $step.kind) {
                    Text("Widerstand").tag(EditableStep.Kind.resistance)
                    Text("% FTP").tag(EditableStep.Kind.ftp)
                    Text("Frei").tag(EditableStep.Kind.free)
                }
                .pickerStyle(.segmented)
                .onChange(of: step.kind) { _, kind in
                    // Sensible start values when switching.
                    step.value = kind == .ftp ? 75 : 0
                }
                switch step.kind {
                case .resistance:
                    Stepper(value: $step.value, in: -10...20) {
                        LabeledContent("Stufe gegenüber flach", value: step.value > 0 ? "+\(step.value)" : "\(step.value)")
                    }
                case .ftp:
                    Stepper(value: $step.value, in: 30...200, step: 5) {
                        LabeledContent("Ziel", value: String(localized: "\(step.value) % FTP"))
                    }
                case .free:
                    Text("Widerstand stellst du selbst ein.").font(.caption).foregroundStyle(Theme.dim)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Mutable mirror of `TrainingProgram.Step` for the editor.
struct EditableStep: Identifiable, Hashable {
    enum Kind: Hashable { case resistance, ftp, free }

    var id = UUID()
    var name: String
    var seconds: Int
    var kind: Kind
    /// Level delta (resistance) or percent of FTP (ftp).
    var value: Int

    init(name: String, seconds: Int, kind: Kind, value: Int) {
        self.name = name; self.seconds = seconds; self.kind = kind; self.value = value
    }

    init(_ step: TrainingProgram.Step) {
        name = step.name
        seconds = step.seconds
        if let pct = step.ftpPercent {
            kind = .ftp; value = Int((pct * 100).rounded())
        } else if let delta = step.resistanceDelta {
            kind = .resistance; value = delta
        } else {
            kind = .free; value = 0
        }
    }

    var step: TrainingProgram.Step {
        switch kind {
        case .resistance: return .init(name: name, seconds: seconds, resistanceDelta: value)
        case .ftp: return .init(name: name, seconds: seconds, resistanceDelta: nil, ftpPercent: Double(value) / 100)
        case .free: return .init(name: name, seconds: seconds, resistanceDelta: nil)
        }
    }

    var summary: String {
        switch kind {
        case .resistance: return value == 0 ? String(localized: "Widerstand flach") : String(localized: "Widerstand \(value > 0 ? "+" : "")\(value)")
        case .ftp: return String(localized: "Auto-Watt \(value) %")
        case .free: return String(localized: "Frei")
        }
    }

    var color: Color {
        guard let i = step.intensity else { return .white.opacity(0.4) }
        switch i {
        case ..<(-1): return Theme.zones[1]
        case ..<3: return Theme.zones[2]
        case ..<6: return Theme.zones[3]
        case ..<9: return Theme.zones[4]
        default: return Theme.zones[5]
        }
    }
}
