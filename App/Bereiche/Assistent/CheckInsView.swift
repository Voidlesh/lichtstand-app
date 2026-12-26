import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI
import UIKit

extension AppModel {
    /// Selbst gelöscht: Der Check-in verschwindet auch aus „Änderungen“. Seine Gespräche bleiben.
    func deleteCheckIn(_ id: UUID) {
        update(\.checkIns, recompute: false) { $0.removeAll { $0.id == id } }
        updateChanges { $0.forget(checkIn: id) }
        removeCopies(of: ["checkIns", "changes"])      // die Aufgabe steht auch in „Änderungen“
    }

    /// Sichert einen neuen oder geänderten Check-in. Geprüft wird genauso wie beim Assistenten.
    func saveCheckIn(_ draft: CheckIn, at now: Date) throws(CheckIn.Problem) {
        let new = try data.checkIns.checked(draft, at: now)
        update(\.checkIns, recompute: false) { all in
            if let index = all.firstIndex(where: { $0.id == new.id }) { all[index] = new } else { all.append(new) }
        }
    }
}

/// Alle Check-ins: ansehen, ändern, pausieren, löschen und neu anlegen.
struct CheckInsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @State private var edited: Bearbeitet?
    @State private var doomed: CheckIn?
    @State private var problem: String?
    @State private var isDenied = false

    private var checkIns: [CheckIn] { model.data.checkIns }

    var body: some View {
        // Um das ganze Formular: Darin gälte die Zeitansicht als eine einzige Zeile.
        TimelineView(.everyMinute) { _ in form(at: Gespraeche.now) }
        .navigationTitle("Check-ins").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $edited) { CheckInBearbeiten($0.checkIn, isNew: $0.isNew) }
        .rueckfrage("Check-in löschen?", isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }), presenting: doomed) { checkIn in
            Button("Löschen", role: .destructive) { model.deleteCheckIn(checkIn.id) }
            Button("Abbrechen", role: .cancel) { doomed = nil }
        } message: { checkIn in Text("„\(checkIn.title)“ kommt dann nicht mehr. Gespräche daraus bleiben gespeichert.") }
        .rueckfrage("Das geht gerade nicht", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } }), presenting: problem) { _ in
            Button("OK") { problem = nil }
        } message: { Text($0) }
        .task { isDenied = await Reminders.isDenied() }
        // Zurück aus den iPhone-Einstellungen kann es sich geändert haben. Geplant wird dabei von selbst neu.
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { isDenied = await Reminders.isDenied() } } }
        .onChange(of: checkIns) { Task { isDenied = await Reminders.isDenied() } }
    }

    private func form(at now: Date) -> some View {
        Form {
            if !model.canRunCheckIns { needsClaude } else if isDenied, !checkIns.isEmpty { denied }
            if !checkIns.isEmpty { list(at: now) } else if model.canRunCheckIns { empty }
            if model.canRunCheckIns { new }
        }
        .unterLeisteAusblenden().lichtForm()
    }

    // MARK: Zustände

    @ViewBuilder private var needsClaude: some View {
        Section {
            EmptyNote(symbol: "sparkles", title: model.isServerBlocked ? "Nicht mit Beispieldaten" : "Dafür brauchst du Claude",
                      text: model.isServerBlocked ? "Check-ins fragen Claude nach deinen eigenen Werten. Im Demo-Modus geht das nicht."
                          : "Check-ins beantwortet nur Claude. Wähle „Lichtstand mit Claude“ eine Seite zurück aus und stimme zu.\(checkIns.isEmpty ? "" : " Bis dahin kommt keine Mitteilung.")")
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        }
        // Eigener Abschnitt: Unter der runden Karte stünde die Zeile sonst mit eckigen Oberkanten.
        if model.isServerBlocked { Section { Button(ganz: "Demo-Modus ausschalten") { model.switchDemo(false, router) }.formularZeile() }.listRowBackground(Theme.card) }
    }

    private var denied: some View {
        Section {
            Text.ganz("iOS zeigt keine Mitteilungen von Lichtstand. Offene Check-ins findest du trotzdem beim Assistenten, in jedem Gespräch, das nicht vertraulich ist.").foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            Button(ganz: "iPhone-Einstellungen öffnen") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } }.formularZeile()
        }
        .listRowBackground(Theme.card)
    }

    private var empty: some View {
        Section {
            EmptyNote(symbol: "bell.fill", title: "Noch keine Check-ins", text: "Lass dich zu festen Zeiten erinnern. Tippst du auf die Mitteilung, stellt Lichtstand dem Assistenten deine Aufgabe.")
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        }
    }

    // MARK: Liste

    private func list(at now: Date) -> some View {
        Section {
            ForEach(checkIns) { checkIn in
                Button { edited = Bearbeitet(checkIn: checkIn, isNew: false) } label: { row(checkIn, now) }.buttonStyle(.plain).formularZeile()
                    .accessibilityHint("Öffnet den Check-in zum Bearbeiten").accessibilityIdentifier("check-in-zeile")
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        // Ohne die Rolle: Sonst verschwände die Zeile schon vor der Rückfrage.
                        Button("Löschen", systemImage: "trash") { doomed = checkIn }.tint(Theme.alert)
                        if !checkIn.isOver(at: now) {
                            Button(checkIn.isPaused ? "Fortsetzen" : "Pausieren", systemImage: checkIn.isPaused ? "play.fill" : "pause.fill") { togglePause(checkIn, now) }.tint(Theme.cardStrong)
                        }
                    }
            }
        } header: { Text.ganz("\(checkIns.filter { $0.isActive(at: now) }.count) von \(CheckIn.most) aktiv") } footer: {
            Text.ganz("Die Mitteilung nennt keine Werte. Gefragt wird erst, wenn du sie öffnest. Lichtstand plant etwa eine Woche voraus. Öffnest du die App länger nicht, können Mitteilungen ausbleiben.")
        }
        .listRowBackground(Theme.card)
    }

    private func row(_ checkIn: CheckIn, _ now: Date) -> some View {
        ZeichenReihe(alignment: .center) {
            FarbSymbol(symbol: checkIn.isActive(at: now) ? "bell.fill" : "pause.fill", color: checkIn.isActive(at: now) ? Theme.load : Theme.textFaint)
        } content: {
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(checkIn.title).foregroundStyle(Theme.text)
                Text.ganz(checkIn.rhythmText).font(.footnote).foregroundStyle(Theme.textSoft)
                Text.ganz(status(checkIn, now)).font(.footnote).foregroundStyle(Theme.textSoft)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Theme.Space.xs).contentShape(.rect).accessibilityElement(children: .combine)
    }

    private func status(_ checkIn: CheckIn, _ now: Date) -> String {
        // Kann nur vorkommen, wenn eine neue Fassung mehr Wörter schützt.
        if checkIn.shareableTask == nil { return "Kommt nicht, weil die Aufgabe um geschützte Werte geht. Ändere sie." }
        if checkIn.isOver(at: now) { return "Beendet" }
        if checkIn.isPaused { return "Pausiert" }
        guard let next = checkIn.next(after: now) else { return "Beendet" }
        let today = DayKey(now)
        return "Nächster: \(next.day == today ? "heute" : next.day == today.adding(1) ? "morgen" : KoerperText.weekdayDate(next.day))"
    }

    private func togglePause(_ checkIn: CheckIn, _ now: Date) {
        var copy = checkIn
        copy.isPaused.toggle()
        do throws(CheckIn.Problem) { try model.saveCheckIn(copy, at: now) } catch { problem = error.text }
    }

    // MARK: Neu

    private var new: some View {
        Section {
            ForEach(CheckInTemplate.allCases) { template in
                Button { edited = Bearbeitet(checkIn: template.draft(at: Gespraeche.now), isNew: true) } label: { FarbLabel(template.title, symbol(template), Theme.accent, detail: template.draft(at: Gespraeche.now).rhythmText) }
                    .formularZeile().accessibilityIdentifier("vorlage-\(template.rawValue)")
            }
            Button {
                edited = Bearbeitet(checkIn: CheckIn(title: "", task: "", rhythm: .daily, hour: 8, minute: 0, since: Gespraeche.now), isNew: true)
            } label: { FarbLabel("Eigener Check-in", "plus", Theme.accent) }.formularZeile()
        } header: { Text.ganz("Neu anlegen") } footer: { Text.ganz("Du kannst jede Vorlage anpassen, bevor du sie sicherst. Oder sag dem Assistenten, was du möchtest.") }
        .disabled(checkIns.count >= CheckIn.mostKept).listRowBackground(Theme.card)
    }

    private func symbol(_ template: CheckInTemplate) -> String {
        switch template { case .morning: "sunrise.fill"; case .evening: "moon.fill"; case .week: "calendar"; case .month: "chart.bar.fill"; case .trainingDay: "dumbbell.fill" }
    }

    private struct Bearbeitet: Identifiable { let checkIn: CheckIn, isNew: Bool; var id: UUID { checkIn.id } }
}
