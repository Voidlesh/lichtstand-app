import LichtstandKit
import LichtstandUI
import SwiftUI

/// Eine Änderung mit Zeichen, Quelle, Uhrzeit und „Rückgängig“. Im Gespräch und auf der Seite „Änderungen“ dieselbe Zeile.
struct Aktionszeile: View {
    @Environment(AppModel.self) private var model
    let record: ChangeRecord
    @State private var isBusy = false
    /// Das Zurücknehmen dauert so lange, dass der Knopf es sagen muss.
    @State private var isSlow = false
    @State private var asksToReset = false
    @State private var problem: String?

    var body: some View {
        #if DEBUG
        let _ = RollZaehler.shared.drewLine()
        #endif
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Aktionssymbol(record: record)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.displaySummary).font(.subheadline.weight(.semibold)).foregroundStyle(isPast ? Theme.textSoft : Theme.text)
                    .padding(.top, 2)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.Space.s) { origin; Spacer(minLength: Theme.Space.s); undoButton }.padding(.vertical, undoInset)
                    VStack(alignment: .leading, spacing: 0) { origin; undoButton }
                }
                if let state = record.stateText { Text(state).font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft) }
                if let note = record.note {
                    Label { Text(note).foregroundStyle(Theme.textSoft) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }
                        .font(.footnote).padding(.top, 2)
                }
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .alert("Du hast das danach selbst geändert. Trotzdem zurücksetzen?", isPresented: $asksToReset) {
            Button("Zurücksetzen", role: .destructive) { undo(force: true) }
            Button("Abbrechen", role: .cancel) { asksToReset = false }
        } message: { Text("Danach steht wieder da, was vor „\(record.summary)“ da stand.") }
        .alert("Das ging nicht", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) { problem = nil }
        } message: { Text(problem ?? "") }
    }

    private var origin: some View {
        Text("\(record.authorName) · \(Format.time(record.date))").font(.footnote.monospacedDigit()).foregroundStyle(Theme.textFaint)
    }

    @ViewBuilder private var undoButton: some View {
        if record.canUndo(at: model.clock) {
            Button { undo(force: false) } label: {
                Text(isSlow ? "Wird zurückgenommen …" : "Rückgängig").font(.footnote.weight(.semibold)).underline(!isSlow).foregroundStyle(isSlow ? Theme.textSoft : Theme.text)
                    .multilineTextAlignment(.leading)      // bricht nur in großer Schrift um und steht dann links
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
            case .done, .waiting:
                // Wer den Anfang gehört hat, hört auch das Ende. Schnelles Zurücknehmen braucht keine Ansage.
                if isSlow { AccessibilityNotification.Announcement("Zurückgenommen").post() }
            case .changedSince: asksToReset = true
            case .failed(let text): problem = text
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
            if case .drink(let value, _) = edits.first, value.kind == .caffeine { return ("cup.and.saucer.fill", Theme.goldEdge) }
            return ("drop.fill", Theme.water)
        case "log_meal": return ("fork.knife", Theme.food)
        case "set_journal_entry": return ("book.closed.fill", Theme.sleep)
        case "log_workout": return ("figure.run", Theme.load)
        case "save_routine": return ("dumbbell.fill", Theme.strength)
        case "create_plan", "change_plan", "set_plan_status": return ("calendar", Theme.accent)
        case "undo_change": return ("arrow.uturn.backward", Theme.textSoft)
        default: return ("sparkles", Theme.accent)
        }
    }

    /// `nil`, solange alles normal ist.
    var stateText: String? {
        switch state {
        case .applied, .waiting: nil
        case .running: "Wird ausgeführt"
        case .declined: "Abgelehnt"
        case .undone: "Zurückgenommen"
        case .failed: "Nicht ausgeführt"
        case .expired: "Nach \(Self.waitingDays) Tagen verfallen"
        }
    }
}

extension ChangeRecord.Source {
    var isOwnAI: Bool { if case .connection = self { true } else { false } }
}

extension ChangeRecord {
    /// Zahl und Einheit bleiben in einer Zeile.
    var displaySummary: String { summary.replacingOccurrences(of: " kcal", with: "\u{A0}kcal") }
}
