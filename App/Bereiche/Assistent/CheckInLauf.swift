import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

extension Gespraeche {
    /// Öffnet einen Check-in, aus der Mitteilung oder von der Startseite. Erst jetzt entsteht sein Inhalt. Gab es zu diesem Termin schon einen
    /// Lauf, öffnet sich der. Geht es nicht, steht der Grund im Hinweisfenster.
    func open(_ target: CheckInNotice.Target, _ model: AppModel) {
        guard let checkIn = model.data.checkIns[id: target.checkIn] else { model.notice = "Diesen Check-in gibt es nicht mehr."; return }
        if let last = checkIn.lastRun, last >= target.day, let run = model.data.talks.latestRun(of: checkIn.id) { open(run.id, model); return }
        let term = checkIn.term(on: target.day)
        guard model.canRunCheckIns else { model.notice = model.isServerBlocked ? "Mit Beispieldaten laufen keine Check-ins." : "Check-ins beantwortet nur Claude, und nur mit deiner Zustimmung. Beides findest du in den Einstellungen unter „Assistent“."; return }
        let question = CoachQuestion(checkIn: checkIn.task, term: term)
        guard question.outgoing != nil else { model.notice = "Die Aufgabe von „\(checkIn.title)“ nennt etwas Geschütztes und geht deshalb nicht an Claude. Ändere sie in den Einstellungen unter „Check-ins“."; return }
        begin(CoachGespraech(run: checkIn, term: term))
        // Vor der Frage: Endet die App mittendrin, läuft derselbe Termin nicht noch einmal.
        model.update(\.checkIns, recompute: false) { $0.ran(CheckIn.Occurrence(checkIn: checkIn.id, day: target.day, date: Self.now)) }
        Task { await CheckInMitteilungen.reschedule(model) }
        current.ask(question, model: model)
    }

    /// Offene Check-ins, die der Assistent gerade zeigt. Auch der Punkt an der Kugel fragt hier: Er verspricht nie, was dort nicht steht.
    /// In einem vertraulichen Gespräch keine, und keine, solange Hilfe den Platz braucht. In sehr großer Schrift gehen auch Foto und Korb vor.
    func shownCheckIns(_ model: AppModel, isLarge: Bool) -> [CheckIn.Occurrence] {
        let last = current.messages.last
        if current.lifetime != nil || last?.isEmergency == true { return [] }
        if isLarge, last?.calls.isEmpty == false || current.entry.photo != nil || model.actions.basket(in: current.id) != nil { return [] }
        return model.dueCheckIns(at: Self.now)
    }
}

/// Offene Check-ins, auf der Startseite alle als Karten, im Gespräch schmal über dem Eingabefeld. Gefragt wird erst nach dem Antippen.
struct OffeneCheckIns: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var isNarrow = false
    let open: (CheckInNotice.Target) -> Void

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let due = Gespraeche.shared.shownCheckIns(model, isLarge: typeSize.isAccessibilitySize)
            if isNarrow {
                // Ohne offenen Check-in nimmt die Zeile keinen Platz, auch keinen Abstand.
                VStack(spacing: 0) { if let first = due.first { narrow(first, more: due.count - 1).padding(.bottom, Theme.Space.m) } }
            } else if !due.isEmpty {
                VStack(spacing: Theme.Space.s) {
                    ForEach(due, id: \.checkIn) { one in
                        if let checkIn = model.data.checkIns[id: one.checkIn] {
                            Button { open(CheckInNotice.Target(checkIn: one.checkIn, day: one.day)) } label: { row(checkIn, one) }
                                .buttonStyle(.card).accessibilityHint("Stellt dem Assistenten deine Aufgabe").accessibilityIdentifier("check-in-offen")
                        }
                    }
                }
                .padding(.horizontal, Theme.Space.l)
            }
        }
    }

    /// Der Termin kann höchstens einen Tag her sein.
    private func when(_ one: CheckIn.Occurrence) -> String { "Check-in von \(one.day == DayKey(Gespraeche.now) ? "" : "gestern, ")\(Format.time(one.date)) Uhr" }

    /// Eine Zeile, wie die Vorschläge darüber. Weitere kommen danach dran. In sehr großer Schrift nur der Name in höchstens zwei Zeilen,
    /// sonst bliebe vom Gespräch nichts übrig. VoiceOver liest immer alles.
    @ViewBuilder private func narrow(_ one: CheckIn.Occurrence, more: Int) -> some View {
        if let checkIn = model.data.checkIns[id: one.checkIn] {
            let full = "\(checkIn.title), \(when(one))\(more > 0 ? ", noch \(more) offen" : "")", isLarge = typeSize.isAccessibilitySize
            Button { open(CheckInNotice.Target(checkIn: one.checkIn, day: one.day)) } label: {
                Label { Text.ganz(isLarge ? checkIn.title : full).lineLimit(isLarge ? 2 : nil).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "sunrise.fill").foregroundStyle(Theme.load) }
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.text).padding(.horizontal, Theme.Space.xs).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            }
            .buttonStyle(.glass).padding(.horizontal, Theme.Space.l).accessibilityLabel(full).accessibilityHint("Stellt dem Assistenten deine Aufgabe in einem neuen Gespräch").accessibilityIdentifier("check-in-offen")
        }
    }

    private func row(_ checkIn: CheckIn, _ one: CheckIn.Occurrence) -> some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: "sunrise.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.load)
                .frame(width: 42, height: 42).background(Theme.load.opacity(0.16), in: .circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(checkIn.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text.ganz(when(one)).font(.footnote).foregroundStyle(Theme.textSoft)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            ArrowBadge()
        }
        .padding(14).glassCard(padding: 0, radius: 22).accessibilityElement(children: .combine)
    }
}

/// Was ein Check-in tut, in Vorschlag und Zeile gleich: Zeitpunkt, die ganze Aufgabe und dass sie jedes Mal hinausgeht.
struct CheckInInhalt: View {
    let checkIn: CheckIn
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text.ganz(checkIn.rhythmText + (checkIn.end.map { ", bis \(KoerperText.date($0))" } ?? "") + (checkIn.isPaused ? ", pausiert" : "")).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text)
            Text.ganz(checkIn.task).font(.footnote).foregroundStyle(Theme.text)
            Text.ganz(Self.note).font(.footnote).foregroundStyle(Theme.textSoft)
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
    static let note = "Diese Aufgabe geht bei jedem Öffnen an Claude."
}
