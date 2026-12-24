#if DEBUG
import Foundation
import LichtstandKit
import SwiftUI

/// Nur für Bilder und Tests: eine Liste mit jeder Art von Gespräch. Danach verhält sie sich wie die echte.
struct GespraecheBeispiel: View {
    @Environment(AppModel.self) private var model
    @State private var isFilled = false

    var body: some View {
        GespraecheView { _ in }.task(id: model.phase == .ready) {
            guard model.phase == .ready, !isFilled else { return }
            isFilled = true
            let now = Gespraeche.now
            let rows: [(hours: Double, question: String, answer: String)] = [
                (0, "Wie war mein Schlaf in dieser Woche?", "Du hast recht gleichmäßig geschlafen."), (0.2, "Was mache ich gegen Muskelkater?", "Bleib locker in Bewegung."),
                (26, "Welches Frühstück passt vor einem langen Lauf, wenn ich nur wenig Zeit habe?", "Ein Brötchen mit Honig reicht."), (80, "Warum bin ich nachmittags müde?", "Oft liegt es am kurzen Schlaf."),
                (400, "Plan für zehn Kilometer", "Dreimal pro Woche genügt."),
            ]
            let list: [Conversation] = rows.enumerated().map { index, row in
                var talk = Conversation(at: now.addingTimeInterval(-row.hours * 3600), lifetime: index == 1 ? .hour : nil, usesMemory: true, provider: .rules, isThorough: false, persona: .calm, sharing: "")
                talk.items = [Conversation.Item(isQuestion: true, text: row.question), Conversation.Item(isQuestion: false, text: row.answer)]
                talk.isPinned = index == 4; talk.isUnread = index == 0
                return talk
            }
            model.update(\.talks, recompute: false) { talks in talks.removeAll(); for talk in list { talks.put(talk) } }
        }
    }
}

/// Drei Zeilen, eine davon vom Assistenten.
struct GedaechtnisBeispiel: View {
    @Environment(AppModel.self) private var model
    @State private var isFilled = false

    var body: some View {
        GedaechtnisView().task(id: model.phase == .ready) {
            guard model.phase == .ready, !isFilled else { return }
            isFilled = true
            let now = Date()
            model.update(\.memories, recompute: false) { book in
                book = MemoryBook()
                for (text, isOwn) in [("Trainiert am liebsten morgens.", false), ("Isst kein Fleisch.", true), ("Will im Herbst eine Radtour an der Küste machen und dafür langsam mehr Ausdauer aufbauen.", true)] {
                    _ = try? book.add(text, at: now, isOwn: isOwn)
                }
            }
        }
    }
}
#endif
