import LichtstandKit
import LichtstandUI
import SwiftUI

/// Training ohne Uhr nachtragen, z. B. eine Runde Tennis. Als Sheet gedacht, bringt seinen NavigationStack mit.
struct TrainingEintragenView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let preset: TrainingEintragVorgabe?
    @State private var kind: WorkoutKind = .running
    @State private var start = Date()
    @State private var minutes = 60
    @State private var effort: Double?
    @State private var title = ""
    @State private var startTouched = false
    @State private var isPrepared = false
    /// Tag, an dem das Blatt aufging.
    @State private var opened = DayKey.today

    init(vorgabe: TrainingEintragVorgabe? = nil) { preset = vorgabe }

    private static let durations = [30, 45, 60, 75, 90, 120]
    private var end: Date { start.addingTimeInterval(Double(minutes) * 60) }
    private var problem: String? {
        if end > Date().addingTimeInterval(60) { return "Das Training wäre erst um \(Format.time(end)) zu Ende. Prüf Beginn und Dauer." }
        return effort == nil ? "Schätz noch die Anstrengung ein. Ohne Puls wird die Belastung daraus berechnet." : nil
    }
    private var overlap: Workout? {
        model.trainingActivities(on: DayKey(start)).first { min($0.end, end) > max($0.start, start) }
    }

    var body: some View {
        NavigationStack {
            TrainingSeite {
                VStack(spacing: 10) { whatCard; whenCard }
                TrainingAbschnitt("Anstrengung") { TrainingAnstrengung(value: $effort).glassCard() }
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    notes
                    TrainingHauptknopf("Training sichern", symbol: "checkmark", action: save).disabled(problem != nil)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .trainingScreen()
            .navigationTitle("Training eintragen").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        }
        .onAppear(perform: prepare)
    }

    private var whatCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: 14) {
                TrainingSymbol(kind.trainingSymbol, color: kind.trainingColor, size: 44)
                Picker(selection: $kind) {
                    ForEach(WorkoutKind.allCases) { item in Label(ganz: item.name, systemImage: item.trainingSymbol).labelStyle(ZeichenUeberText()).tag(item) }
                } label: { Text("Sportart").foregroundStyle(Theme.text) }
                    .pickerStyle(.navigationLink).frame(minHeight: 44)
            }
            Divider().overlay(Theme.line)
            TextField(leise: "Titel oder Notiz, z. B. Abendrunde", text: $title, axis: .vertical).foregroundStyle(Theme.text).frame(minHeight: 44).tippKasten()
        }
        .glassCard()
    }

    private var whenCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            DatePicker("Beginn", selection: Binding(get: { start }, set: { start = $0; startTouched = true }), in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                .foregroundStyle(Theme.text).tint(Theme.accent)
            Divider().overlay(Theme.line)
            Stepper(value: Binding(get: { minutes }, set: { setMinutes($0) }), in: 5...600, step: 5) {
                HStack { Text("Dauer"); Spacer(); Text.ganz(Format.duration(Double(minutes))).scaledFigure(20, relativeTo: .headline) }.foregroundStyle(Theme.text)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
                ForEach(Self.durations, id: \.self) { value in durationButton(value) }
            }
        }
        .glassCard()
    }

    private func durationButton(_ value: Int) -> some View {
        TrainingWahl("\(value) Min.", isOn: minutes == value) { setMinutes(value) }
    }

    @ViewBuilder private var notes: some View {
        if let problem { Label(ganz: problem, systemImage: "info.circle").labelStyle(ZeichenUeberText()).font(.footnote).foregroundStyle(Theme.textSoft) }
        if let overlap {
            Label(ganz: "In dieser Zeit gibt es schon ein Training: \(overlap.title ?? overlap.kind.name), \(Format.time(overlap.start)). Überschneiden sie sich zum großen Teil, zählt nur eines davon.", systemImage: "square.on.square").labelStyle(ZeichenUeberText())
                .font(.footnote).foregroundStyle(Theme.attention)
        }
    }

    private func prepare() {
        guard !isPrepared else { return }
        isPrepared = true; opened = .today
        kind = preset?.kind ?? model.data.manualWorkouts.last?.kind ?? .running
        minutes = min(max(preset?.minutes ?? 60, 5), 600)
        title = preset?.title ?? ""
        let day = preset?.day ?? .today
        if day < .today {
            // Vergangene Tage: üblicher Trainingsabend als Ausgangspunkt.
            start = day.start().addingTimeInterval(18 * 3600)
            startTouched = true
        } else { start = justFinished }
    }

    /// Ohne eigene Zeitangabe endet das Training jetzt, nach Mitternacht bleibt es am Tag des Öffnens.
    private func setMinutes(_ value: Int) {
        minutes = value
        if !startTouched { start = justFinished }
    }
    private var justFinished: Date { opened.trainingStart(minutes: minutes, now: Date(), keeping: start) }

    private func save() {
        guard problem == nil, let effort else { return }
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        model.addManualWorkout(Workout(kind: kind, start: start, end: end, title: clean.isEmpty ? nil : clean, effort: effort, isManual: true))
        if let plan = preset?.planID, let unit = preset?.unitID { model.setUnit(unit, in: plan, done: true) }
        dismiss()
    }
}
