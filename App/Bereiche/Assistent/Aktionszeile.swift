import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Eine Änderung mit Zeichen, Quelle, Uhrzeit und „Rückgängig“. Im Gespräch und auf der Seite „Änderungen“ dieselbe Zeile.
struct Aktionszeile: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    let record: ChangeRecord
    /// Im Gespräch steht unter einer neuen Routine, was darin ist.
    var showsContent = false
    /// Auf der Seite „Änderungen“ stehen die einzelnen Zeilen erst nach einem Tipp da, sonst gleich. `true`: von Anfang an offen.
    var unfolds: Bool?
    @State private var isOpen: Bool?
    @State private var isBusy = false
    /// Das Zurücknehmen dauert so lange, dass der Knopf es sagen muss.
    @State private var isSlow = false
    @State private var asksToReset = false
    @State private var problem: String?

    var body: some View {
        #if DEBUG
        let _ = RollZaehler.shared.drewLine()
        #endif
        ZeichenReihe {
            Aktionssymbol(record: record)
        } content: {
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(memory?.title ?? record.summary).font(.subheadline.weight(.semibold)).foregroundStyle(isPast ? Theme.textSoft : Theme.text)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2)
                if let memory { Text.ganz(memory.text).font(.subheadline).foregroundStyle(isPast ? Theme.textSoft : Theme.text) }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.Space.m) {
                        origin; Spacer(minLength: 0)
                        // Feste Breite: Sonst nimmt der Zwischenraum ihnen Platz weg und „Rückgängig“ trennt sich.
                        HStack(spacing: Theme.Space.xl) { openButton; undoButton(spinner: .leading) }.fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.vertical, undoInset)
                    VStack(alignment: .leading, spacing: 0) {
                        origin
                        // Auch hier feste Breite. In den größten Schriften passen beide nicht nebeneinander.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: Theme.Space.l) { openButton; undoButton(spinner: .trailing) }.fixedSize(horizontal: true, vertical: false)
                            VStack(alignment: .leading, spacing: 0) { openButton; undoButton(spinner: .trailing) }
                        }
                    }
                }
                details
                if showsContent, record.state == .applied, record.actionID == "save_routine" { Vorschlagsinhalt(edits: record.edits).padding(.vertical, Theme.Space.xs) }
                if showsContent, record.state == .applied, record.actionID == "save_check_in" { Vorschlagsinhalt(edits: record.edits).padding(.vertical, Theme.Space.xs) }
                if showsContent, record.state == .applied, remembered.count > 1 {
                    ForEach(remembered) { Text.ganz($0.text).font(.footnote).foregroundStyle(Theme.textSoft).padding(.vertical, 1) }
                }
                if let done = record.doneText {
                    // Ein einzelnes Wort wird in den größten Schriften eher kleiner als getrennt.
                    Label { Text.ganz(done).foregroundStyle(Theme.text).lineLimit(done.contains(" ") ? nil : 1).minimumScaleFactor(0.6) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good) }.labelStyle(ZeichenUeberText()).font(.footnote.weight(.medium))
                }
                if let state = record.stateText { Text.ganz(state).font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft) }
                if let note = record.note {
                    Label { Text.ganz(note).foregroundStyle(Theme.textSoft) } icon: {
                        Image(systemName: record.isReplaced ? "arrow.triangle.2.circlepath" : "exclamationmark.triangle.fill").foregroundStyle(record.isReplaced ? Theme.textFaint : Theme.attention)
                    }
                    .labelStyle(ZeichenUeberText()).font(.footnote).padding(.top, 2)
                }
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .rueckfrage("Das hat sich danach geändert. Trotzdem zurücksetzen?", isPresented: $asksToReset) {
            Button("Zurücksetzen", role: .destructive) { undo(force: true) }
            Button("Abbrechen", role: .cancel) { asksToReset = false }
        } message: { Text("Alles, was danach geändert wurde, geht dabei verloren.") }
        .rueckfrage("Das ging nicht", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) { problem = nil }
        } message: { Text(problem ?? "") }
    }

    private var remembered: [Memory] { record.edits.compactMap { if case .memory(nil, let memory) = $0 { memory } else { nil } } }

    /// Eine einzelne Zeile fürs Gedächtnis ist bis zu 200 Zeichen lang. In der Überschrift stünde sie ganz fett da.
    private var memory: (title: String, text: String)? {
        guard record.edits.count == 1, case .memory(let before, let after) = record.edits[0] else { return nil }
        switch record.actionID {
        case "remember": return after.map { ("Gemerkt", $0.text) }
        case "forget": return before.map { ("Vergessen", $0.text) }
        default: return nil
        }
    }

    /// Was genau geändert wurde. Ohne Nachfrage gab es davor keine Vorschau, und „Öffnen“ zeigt nur den Stand danach.
    @ViewBuilder private var details: some View {
        let lines = record.shownLines ?? [], isRoutine = record.actionID == "save_routine" && !showsContent
        if record.state == .applied || (record.state == .undone && unfolds != nil), !lines.isEmpty || isRoutine {
            let shows = isOpen ?? unfolds ?? true
            if unfolds != nil {
                Button { isOpen = !shows } label: {
                    Label { Text.ganz("Einzelheiten").font(.footnote.weight(.semibold)).underline() } icon: { Image(systemName: shows ? "chevron.up" : "chevron.down").font(.caption2.weight(.semibold)) }
                        .labelStyle(ZeichenUeberText()).foregroundStyle(Theme.text)
                }
                .buttonStyle(TextButtonStyle(alignment: .leading)).accessibilityLabel("Einzelheiten: \(record.summary)").accessibilityValue(shows ? "Offen" : "Zu")
            }
            if shows {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    if isRoutine { Vorschlagsinhalt(edits: record.edits) }
                    ForEach(lines.indices, id: \.self) { Text.ganz(lines[$0].planLine).accessibilityLabel(lines[$0]).font(.footnote).foregroundStyle(Theme.textSoft) }
                }
                .padding(.vertical, Theme.Space.xs)
            }
        }
    }

    private var origin: some View {
        Text.ganz("\(record.authorName) · \(Format.clock(record.date))").font(.footnote.monospacedDigit()).foregroundStyle(Theme.textFaint)
    }

    /// Führt zum Plan oder zur Routine, solange es sie gibt.
    private var target: AppRouter.Sheet? {
        guard record.state == .applied else { return nil }
        for edit in record.edits {
            switch edit {
            case .plan(_, let plan?) where model.data.plans.contains(where: { $0.id == plan.id }): return .plan(plan.id)
            case .routine(_, let routine?): return model.data.routines.first { $0.id == routine.id }.map(AppRouter.Sheet.routine)
            default: break
            }
        }
        return nil
    }

    @ViewBuilder private var openButton: some View {
        if let target {
            Button { router.openAlone(target) } label: { Text("Öffnen").font(.footnote.weight(.semibold)).underline().foregroundStyle(Theme.text) }
                .buttonStyle(TextButtonStyle(alignment: .trailing)).accessibilityLabel("Öffnen: \(record.summary)")
        }
    }

    /// `spinner`: die Seite mit freiem Platz. Der Ladekreis liegt daneben, ohne Platz zu nehmen, sonst spränge die Karte.
    @ViewBuilder private func undoButton(spinner side: HorizontalAlignment) -> some View {
        if record.canUndo(at: model.clock) {
            Button { undo(force: false) } label: {
                Text("Rückgängig").font(.footnote.weight(.semibold)).underline(!isSlow).foregroundStyle(isSlow ? Theme.textSoft : Theme.text)
                    .overlay(alignment: Alignment(horizontal: side, vertical: .center)) {
                        if isSlow {
                            ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 14, height: 14).tint(Theme.textSoft)
                                .offset(x: side == .leading ? -20 : 20).accessibilityHidden(true)
                        }
                    }
            }
            .buttonStyle(TextButtonStyle(alignment: .trailing)).disabled(isBusy)
            .accessibilityLabel("\(isSlow ? "Wird zurückgenommen" : "Rückgängig"): \(record.summary)")
        }
    }

    /// Der Knopf ist zum Tippen 44 Punkte hoch, die Zeile soll dadurch nicht auseinanderfallen.
    private var undoInset: CGFloat { record.canUndo(at: model.clock) ? -Theme.Space.m : 0 }

    private var isPast: Bool { record.state != .applied || record.target != nil }

    private func undo(force: Bool) {
        isBusy = true
        let hint = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            isSlow = true
            AccessibilityNotification.Announcement("Wird zurückgenommen").post()
        }
        Task {
            defer { hint.cancel(); isBusy = false; isSlow = false }
            switch await model.actions.undo(record.id, force: force) {
            case .done:
                Gespraeche.shared.noted(.undone, record, model)
                // Wer den Anfang gehört hat, hört auch das Ende. Schnelles Zurücknehmen braucht keine Ansage.
                if isSlow { AccessibilityNotification.Announcement("Zurückgenommen").post() }
            case .waiting: break
            case .changedSince: asksToReset = true
            case .failed(let text, _): problem = text
            }
        }
    }
}

/// Zeichen der Änderung in einem farbigen Kreis.
struct Aktionssymbol: View {
    let record: ChangeRecord
    var body: some View {
        let look = record.look
        Image(systemName: look.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(look.color)
            .frame(width: 40, height: 40).background(look.color.opacity(0.16), in: .circle).accessibilityHidden(true)
    }
}

extension ChangeRecord {
    var look: (symbol: String, color: Color) {
        switch actionID {
        case "log_drink":
            // Ein Vorschlag hat noch keine `edits`.
            if case .drink(let value, _) = edits.first, value.kind == .caffeine { return ("cup.and.saucer.fill", Theme.goldEdge) }
            if arguments?["kind"]?.text == "caffeine" { return ("cup.and.saucer.fill", Theme.goldEdge) }
            return ("drop.fill", Theme.water)
        case "log_meal": return ("fork.knife", Theme.food)
        case "set_journal_entry": return ("book.closed.fill", Theme.sleep)
        case "log_workout": return ("figure.run", Theme.load)
        case "save_routine": return ("dumbbell.fill", Theme.strength)
        case "create_plan", "change_plan", "set_plan_status": return ("calendar", Theme.accent)
        case "undo_change": return ("arrow.uturn.backward", Theme.textSoft)
        case "remember": return ("brain.head.profile", Theme.accent)
        case "forget": return ("eraser.fill", Theme.textSoft)
        case "save_check_in": return ("bell.fill", Theme.load)
        case "delete_check_in": return ("bell.slash.fill", Theme.textSoft)
        default: return ("sparkles", Theme.accent)
        }
    }

    /// Was aus einem Vorschlag geworden ist. Alles andere sagt es schon in seiner Zeile, etwa „300 ml Wasser eingetragen“.
    var doneText: String? {
        guard state == .applied, isProposal else { return nil }
        if ranUnasked == true { return actionID == "create_plan" ? "Ohne Nachfrage angelegt" : "Ohne Nachfrage geändert" }
        // „Gemerkt“, „Vergessen“ und „300 ml Wasser eingetragen“ sagen es schon.
        if ["remember", "forget", "log_drink", "set_journal_entry", "log_workout"].contains(actionID) { return nil }
        if actionID == "log_meal" { return edits.contains { if case .meal(_, let meal?) = $0 { meal.isEstimated } else { false } } ? "Eingetragen, geschätzt" : "Eingetragen" }
        let isDraft = edits.contains { if case .plan(nil, let plan?) = $0 { plan.status == .draft } else { false } }
        return isDraft ? "Als Entwurf gesichert" : "Übernommen"
    }

    /// `nil`, solange alles normal ist.
    var stateText: String? {
        switch state {
        case .applied, .waiting: nil
        case .running: "Wird ausgeführt"
        case .declined: outside?.reason == "not_allowed" ? "Nicht ausgeführt. \(authorName) darf das nicht mehr." : isReplaced ? nil : "Verworfen"
        case .withdrawn: withdrawnText
        case .undone: "Zurückgenommen"
        case .failed: "Nicht ausgeführt"
        case .expired: "Nach \(Self.waitingDays) Tagen verfallen"
        }
    }
}

extension String {
    /// Zeile einer Planänderung: Der Pfeil und die Nummer der Woche bleiben beim Wort davor.
    var planLine: String { tidyUnits.replacingOccurrences(of: " →", with: "\u{A0}→").replacingOccurrences(of: "Woche ", with: "Woche\u{A0}") }
}

extension ChangeRecord.Source {
    var isOwnAI: Bool { if case .connection = self { true } else { false } }
}
