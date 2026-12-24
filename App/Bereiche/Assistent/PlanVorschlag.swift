import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Eine wartende Änderung: was sie täte, „Übernehmen“ und „Ablehnen“. Bei Planänderungen lässt sich jede Zeile abwählen.
struct PlanVorschlag: View {
    @Environment(AppModel.self) private var model
    let record: ChangeRecord
    @State private var skipped: Set<Int> = []
    @State private var isBusy = false
    @State private var problem: String?

    var body: some View {
        let review = model.actions.review(record, skipping: skipped), left = ignored(review)
        let preview = model.actions.preview(record, skipping: left)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                Aktionssymbol(record: record)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(review)).font(.headline).foregroundStyle(Theme.text)
                    Text("Vorschlag: \(record.authorName), \(Format.time(record.date)) Uhr").font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let note = record.note { hint(note) }
            if let review { VStack(alignment: .leading, spacing: 0) { ForEach(review.changes) { row($0, isOn: !left.contains($0.id)) } } }
            switch preview {
            case .success(let outcome):
                if record.target != nil, outcome.needsConfirmation { hint("Du hast das danach selbst geändert. Beim Übernehmen geht das verloren.") }
                ForEach(consequences(outcome), id: \.self) { Text($0).font(.subheadline).foregroundStyle(Theme.textSoft) }
            case .failure(let failure): if review.map({ left.count < $0.changes.count }) ?? true { hint(failure.userText) }
            }
            if let problem { hint(problem) }
            Button("Übernehmen") { accept(left) }.buttonStyle(.main).disabled(isBusy || preview.isFailure)
            Button { decline() } label: { Text("Ablehnen").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).frame(maxWidth: .infinity) }
                .buttonStyle(TextButtonStyle()).disabled(isBusy).padding(.vertical, -Theme.Space.xs)
        }
        .fixedSize(horizontal: false, vertical: true)
        .glassCard(featured: true)
    }

    private func title(_ review: PlanReview?) -> String { review.map { "Plan „\($0.before.name)“ ändern" } ?? record.displaySummary }

    /// Was der Nutzer inzwischen selbst geändert hat, ist nie angehakt.
    private func ignored(_ review: PlanReview?) -> Set<Int> {
        skipped.union(review?.changes.filter { $0.issue?.isUserConflict == true }.map(\.id) ?? [])
    }

    private func row(_ change: PlanChange, isOn: Bool) -> some View {
        let isBlocked = change.issue?.isUserConflict == true
        return Button { if skipped.remove(change.id) == nil { skipped.insert(change.id) } } label: {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                Image(systemName: isOn ? "checkmark.circle.fill" : isBlocked ? "minus.circle" : "circle").font(.title3)
                    .foregroundStyle(isOn ? Theme.accent : Theme.textFaint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(change.text).font(.subheadline).foregroundStyle(isOn ? Theme.text : Theme.textSoft)
                    if isBlocked { Text("Inzwischen von dir geändert").font(.footnote.weight(.medium)).foregroundStyle(Theme.attention) }
                    else if isOn, let issue = change.issue { Text(issue.userText).font(.footnote).foregroundStyle(Theme.attention) }
                }
                .multilineTextAlignment(.leading).padding(.top, 2)
                Spacer(minLength: 0)
            }
            .padding(.vertical, Theme.Space.s).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).allowsHitTesting(!isBlocked && !isBusy)
        .accessibilityAddTraits(isOn ? .isSelected : []).accessibilityHint(isBlocked ? "" : "Doppeltippen zum An- oder Abwählen")
    }

    private func hint(_ text: String) -> some View {
        Label { Text(text).foregroundStyle(Theme.text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }.font(.subheadline)
    }

    /// Was neben dem Gewünschten passiert oder in der Überschrift fehlt.
    private func consequences(_ outcome: ActionOutcome) -> [String] {
        outcome.edits.compactMap { edit in
            switch edit {
            case .plan(let before?, let after?) where before.status == .active && after.status == .paused && outcome.edits.count > 1:
                return "„\(before.name)“ pausiert dann."
            case .meal(nil, let meal?): // Bei nur einem Lebensmittel stehen Name und Kalorien schon in der Überschrift.
                let grams = "\(Format.number(meal.grams))\u{A0}g"
                return outcome.edits.count == 1 ? "Menge: \(grams)" : "\(meal.food.name): \(grams), \(Format.number(meal.nutrients.kcal))\u{A0}kcal"
            default: return nil
            }
        }
    }

    private func accept(_ left: Set<Int>) {
        isBusy = true; problem = nil
        Task {
            defer { isBusy = false }
            if case .failed(let text) = await model.actions.accept(record.id, skipping: left) { problem = text }
        }
    }

    private func decline() {
        isBusy = true
        Task { await model.actions.decline(record.id); isBusy = false }
    }
}

private extension ActionFailure {
    var isUserConflict: Bool { if case .conflict = self { true } else { false } }
}
private extension Result {
    var isFailure: Bool { if case .failure = self { true } else { false } }
}
