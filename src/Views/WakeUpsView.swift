import SwiftUI

/// Réveils de l'emploi du temps — gérés ici, reflétés dans le calendrier
/// « Lumaris » avec alarme (sonnerie à l'heure dite).
struct WakeUpsView: View {
    let store: WorkspaceStore
    @ObservedObject private var manager = WakeUpManager.shared
    @State private var editing: WakeUp? = nil
    @Environment(\.dismiss) private var dismiss

    private let weekdayChips: [(Int, String)] = [
        (1, "L"), (2, "M"), (3, "M"), (4, "J"), (5, "V"), (6, "S"), (0, "D"),
    ]

    var body: some View {
        NavigationStack {
            List {
                if manager.wakeUps.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun réveil", systemImage: "alarm")
                    } description: {
                        Text("Ajoute un réveil — il sonnera dans l'app Calendrier à l'heure dite, selon tes conditions.")
                    }
                }
                ForEach($manager.wakeUps) { $w in
                    HStack(spacing: 12) {
                        Button {
                            editing = w
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "alarm.fill")
                                    .foregroundStyle(w.enabled ? .orange : .secondary)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(w.time).font(.title3.weight(.semibold).monospacedDigit())
                                    Text(w.label.isEmpty ? "Réveil" : w.label)
                                        .font(.subheadline).foregroundStyle(.secondary)
                                    Text(describe(w))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                        Toggle("", isOn: $w.enabled).labelsHidden()
                            .onChange(of: w.enabled) { _, _ in resync() }
                    }
                }
                .onDelete { manager.wakeUps.remove(atOffsets: $0); resync() }
            }
            .navigationTitle("Réveils")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        editing = WakeUp()
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $editing) { w in
                WakeUpEditorView(wakeUp: w, weekdayChips: weekdayChips) { updated in
                    if let idx = manager.wakeUps.firstIndex(where: { $0.id == updated.id }) {
                        manager.wakeUps[idx] = updated
                    } else {
                        manager.wakeUps.append(updated)
                    }
                    resync()
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func describe(_ w: WakeUp) -> String {
        var parts = [WakeUpManager.modeLabel(w.mode)]
        if w.mode == "custom", !w.days.isEmpty {
            let names = ["dim", "lun", "mar", "mer", "jeu", "ven", "sam"]
            parts.append(w.days.sorted().compactMap { names.indices.contains($0) ? names[$0] : nil }.joined(separator: ", "))
        }
        if w.mode == "once", let d = w.date { parts.append(d) }
        if w.skipHolidays { parts.append("hors fériés") }
        return parts.joined(separator: " · ")
    }

    private func resync() {
        Task { await CalendarSyncManager.shared.syncFromStore(store) }
    }
}

// MARK: - Éditeur

private struct WakeUpEditorView: View {
    let wakeUp: WakeUp
    let weekdayChips: [(Int, String)]
    let onSave: (WakeUp) -> Void

    @State private var draft: WakeUp
    @State private var timeDate = Date()
    @State private var onceDate = Date()
    @Environment(\.dismiss) private var dismiss

    private let modes: [(String, String)] = [
        ("everyDay", "Tous les jours"),
        ("weekdays", "Semaine (lun–ven)"),
        ("weekend", "Week-end"),
        ("courseDays", "Jours de cours"),
        ("holidays", "Jours fériés"),
        ("custom", "Jours précis"),
        ("once", "Date précise"),
    ]

    init(wakeUp: WakeUp, weekdayChips: [(Int, String)], onSave: @escaping (WakeUp) -> Void) {
        self.wakeUp = wakeUp
        self.weekdayChips = weekdayChips
        self.onSave = onSave
        _draft = State(initialValue: wakeUp)
        if let (h, m) = WakeUpManager.parseTime(wakeUp.time) {
            var c = DateComponents(); c.hour = h; c.minute = m
            _timeDate = State(initialValue: Calendar.current.date(from: c) ?? Date())
        }
        if let d = wakeUp.date, let day = TimetableView.dayDate(d) {
            _onceDate = State(initialValue: day)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Réveil") {
                    DatePicker("Heure", selection: $timeDate, displayedComponents: .hourAndMinute)
                    TextField("Libellé", text: $draft.label)
                }
                Section {
                    Picker("Quand", selection: $draft.mode) {
                        ForEach(modes, id: \.0) { Text($1).tag($0) }
                    }
                    if draft.mode == "custom" {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 6) {
                            ForEach(weekdayChips, id: \.0) { d, l in
                                Button {
                                    if draft.days.contains(d) { draft.days.removeAll { $0 == d } }
                                    else { draft.days.append(d) }
                                } label: {
                                    Text(l).font(.caption.weight(.bold))
                                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                                        .background(draft.days.contains(d)
                                            ? Color.orange.opacity(0.3) : Color(.secondarySystemBackground))
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                }.buttonStyle(.plain)
                            }
                        }
                        if draft.days.isEmpty {
                            Text("Aucun jour coché — choisis au moins un jour.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if draft.mode == "once" {
                        DatePicker("Jour", selection: $onceDate, displayedComponents: .date)
                    }
                    if draft.mode != "once" && draft.mode != "holidays" {
                        Toggle("Ignorer les jours fériés", isOn: $draft.skipHolidays)
                    }
                } header: {
                    Text("Condition")
                } footer: {
                    Text(draft.mode == "courseDays"
                         ? "Sonne uniquement les jours où tu as au moins un cours ÉcoleDirecte (semaines A et B confondues)."
                         : draft.mode == "once"
                         ? "Réveil unique à la date et l'heure choisies."
                         : "Le réveil est ajouté au calendrier « Lumaris » avec une alarme — il sonne même app fermée.")
                }
                Section {
                    Toggle("Activé", isOn: $draft.enabled)
                }
            }
            .navigationTitle(wakeUp.label.isEmpty ? "Nouveau réveil" : "Modifier le réveil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        var d = draft
                        let c = Calendar.current.dateComponents([.hour, .minute], from: timeDate)
                        d.time = String(format: "%02d:%02d", c.hour ?? 7, c.minute ?? 0)
                        if d.mode == "once" { d.date = TimetableView.dayKey(onceDate) }
                        else { d.date = nil }
                        onSave(d)
                        dismiss()
                    }
                }
            }
        }
    }
}
