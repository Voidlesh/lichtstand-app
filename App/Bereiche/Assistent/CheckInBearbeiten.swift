import Accessibility
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Einen Check-in anlegen oder ändern. Vor dem Sichern steht da, was bei jedem Öffnen hinausgeht.
struct CheckInBearbeiten: View {
    private enum Art: Hashable { case once, daily, weekly, monthly }

    let isNew: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CheckIn
    @State private var kind: Art
    @State private var weekdays: Set<Int>
    @State private var monthDay: Int
    @State private var day: DayKey
    @State private var problem: CheckIn.Problem?
    @State private var asksToDelete = false
    @State private var asksToDiscard = false
    @FocusState private var isTyping: Bool
    private let original: CheckIn

    init(_ checkIn: CheckIn, isNew: Bool) {
        self.isNew = isNew; original = checkIn
        let today = DayKey(Gespraeche.now)
        var kind = Art.daily, weekdays: Set = [today.weekday], monthDay = today.day, day = today
        switch checkIn.rhythm {
        case .once(let one): kind = .once; day = one
        case .daily: break
        case .weekly(let chosen): kind = .weekly; weekdays = chosen
        case .monthly(let one): kind = .monthly; monthDay = one
        }
        _draft = State(initialValue: checkIn); _kind = State(initialValue: kind); _weekdays = State(initialValue: weekdays)
        _monthDay = State(initialValue: monthDay); _day = State(initialValue: day)
    }

    /// Wie es gesichert würde.
    private var result: CheckIn {
        var new = draft
        new.rhythm = switch kind { case .once: .once(day); case .daily: .daily; case .weekly: .weekly(weekdays: weekdays); case .monthly: .monthly(day: monthDay) }
        // Ein einmaliger Termin endet von selbst.
        if kind == .once { new.end = nil }
        return new
    }
    private var isChanged: Bool { result != original }

    var body: some View {
        NavigationStack {
            Form {
                if let problem {
                    Section {
                        Label { Text.ganz(problem.text).foregroundStyle(Theme.text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }.labelStyle(ZeichenUeberText())
                            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("check-in-problem")
                    }
                    .listRowBackground(Theme.card)
                }
                Section {
                    TextField(leise: "Name", text: $draft.title).focused($isTyping).accessibilityLabel("Name").tippZeile($isTyping)
                } footer: { Text.ganz("Der Name steht in der Mitteilung, auch auf dem Sperrbildschirm. Nennt er etwas Geschütztes, bleibt er weg.") }
                .listRowBackground(Theme.card)
                task
                time
                if !isNew { manage }
            }
            .unterLeisteAusblenden()
            // Auch hier schreibt jemand frei, was ihm fehlt.
            .untenFest { Notrufzeile.talk }
            .lichtForm()
            .environment(\.locale, KoerperText.german)
            .navigationTitle(isNew ? "Neuer Check-in" : "Check-in ändern").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", systemImage: "xmark") { if isChanged { asksToDiscard = true } else { dismiss() } }
                        .confirmationDialog("Änderungen verwerfen?", isPresented: $asksToDiscard, titleVisibility: .visible) { Button("Verwerfen", role: .destructive) { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern", action: save) }
                ToolbarItemGroup(placement: .keyboard) { if isTyping { Spacer(); Button("Fertig") { isTyping = false }.fontWeight(.semibold) } }
            }
            .onChange(of: result) { problem = nil }
        }
        // Getipptes verschwindet nicht durch Wischen.
        .interactiveDismissDisabled(isChanged)
        .presentationDragIndicator(.visible)
    }

    private var task: some View {
        Section {
            TextField(leise: "Zum Beispiel: Sag mir, wie erholt ich bin.", text: $draft.task, axis: .vertical).lineLimit(3...8).focused($isTyping).accessibilityLabel("Aufgabe").schreibzeileSichtbar(draft.task).tippZeile($isTyping)
        } header: { Text.ganz("Aufgabe für den Assistenten") } footer: {
            Text.ganz("Dieser Text geht Wort für Wort an Claude, jedes Mal, wenn du den Check-in öffnest. Lies ihn vor dem Sichern durch. \(draft.task.contains(where: \.isNewline) ? "Zeilenumbrüche werden dabei zu Leerzeichen. " : "")\(draft.task.unicodeScalars.count) von \(CheckIn.longestTask) Zeichen.")
        }
        .listRowBackground(Theme.card)
    }

    // MARK: Zeitpunkt

    private var time: some View {
        Section {
            MenueFeld(title: "Wie oft", selection: $kind, options: [(.daily, "Täglich"), (.weekly, "Wöchentlich"), (.monthly, "Monatlich"), (.once, "Einmal")])
            switch kind {
            case .daily: EmptyView()
            case .weekly: CheckInTage(selection: $weekdays).padding(.vertical, Theme.Space.xs)
                // Sonst beginnt die Linie darunter erst am ersten Buchstaben im Kreis.
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            case .monthly: MenueFeld(title: "Tag im Monat", selection: $monthDay, options: (1...31).map { ($0, $0 == 31 ? "Letzter Tag" : "\($0).") })
            case .once: DatePicker("Tag", selection: date($day), in: DayKey(Gespraeche.now).start()..., displayedComponents: .date).foregroundStyle(Theme.text).tint(Theme.accent).formularZeile()
            }
            DatePicker("Uhrzeit", selection: clock, displayedComponents: .hourAndMinute).foregroundStyle(Theme.text).tint(Theme.accent).formularZeile()
            if kind != .once {
                Toggle("Enddatum", isOn: Binding(get: { draft.end != nil }, set: { draft.end = $0 ? DayKey(Gespraeche.now).adding(30) : nil })).toggleStyle(SchalterStil(isShort: true)).foregroundStyle(Theme.text)
                if let end = draft.end {
                    DatePicker(selection: date(Binding(get: { end }, set: { draft.end = $0 })), in: min(end, DayKey(Gespraeche.now)).start()..., displayedComponents: .date) { Text.ganz("Letzter Tag") }
                        .foregroundStyle(Theme.text).tint(Theme.accent).formularZeile()
                }
            }
        } header: { Text("Zeitpunkt") } footer: {
            Text.ganz("\(kind == .monthly && (29...30).contains(monthDay) ? "In kürzeren Monaten kommt er am letzten Tag. " : "")Die Uhrzeit gilt dort, wo dein iPhone gerade ist.")
        }
        .listRowBackground(Theme.card)
    }

    private func date(_ day: Binding<DayKey>) -> Binding<Date> { Binding(get: { day.wrappedValue.start() }, set: { day.wrappedValue = DayKey($0) }) }

    private var clock: Binding<Date> {
        // Ein fester Tag ohne Zeitumstellung, damit jede Uhrzeit wählbar ist.
        let base = DayKey(year: 2000, month: 1, day: 1).start()
        return Binding(get: { Calendar.current.date(bySettingHour: draft.hour, minute: draft.minute, second: 0, of: base) ?? base }, set: { new in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: new)
            draft.hour = parts.hour ?? draft.hour; draft.minute = parts.minute ?? draft.minute
        })
    }

    // MARK: Verwalten

    private var manage: some View {
        Section {
            Toggle("Pausiert", isOn: $draft.isPaused).toggleStyle(SchalterStil(isShort: true)).foregroundStyle(Theme.text)
            Button { asksToDelete = true } label: { FarbLabel("Check-in löschen", "trash.fill", Theme.alert) }.formularZeile()
                .rueckfrage("Check-in löschen?", isPresented: $asksToDelete) {
                    Button("Löschen", role: .destructive) { model.deleteCheckIn(draft.id); dismiss() }
                    Button("Abbrechen", role: .cancel) { asksToDelete = false }
                } message: { Text("„\(draft.title)“ kommt dann nicht mehr. Gespräche daraus bleiben gespeichert.") }
        }
        .listRowBackground(Theme.card)
    }

    private func save() {
        do throws(CheckIn.Problem) { try model.saveCheckIn(result, at: Gespraeche.now); dismiss() } catch {
            isTyping = false; problem = error
            AccessibilityNotification.Announcement(error.text).post()
        }
    }
}

/// Sieben runde Knöpfe. Bei großer Schrift brechen sie auf zwei Reihen um.
private struct CheckInTage: View {
    @Binding var selection: Set<Int>
    @ScaledMetric(relativeTo: .subheadline) private var size = 44.0

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { ForEach(1...7, id: \.self) { day in button(day); if day < 7 { Spacer(minLength: 0) } } }
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.s) { ForEach(1...4, id: \.self, content: button) }
                HStack(spacing: Theme.Space.s) { ForEach(5...7, id: \.self, content: button) }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func button(_ day: Int) -> some View {
        let isOn = selection.contains(day), width = min(max(size, 40), 68)
        return Button { if isOn { selection.remove(day) } else { selection.insert(day) } } label: {
            Text(TrainingText.weekdaysShort[day - 1]).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(isOn ? Theme.onAccent : Theme.textSoft).frame(width: width, height: width)
                .background(isOn ? Theme.accent : Theme.cardStrong, in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain).accessibilityLabel(TrainingText.weekdays[day - 1]).accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}
