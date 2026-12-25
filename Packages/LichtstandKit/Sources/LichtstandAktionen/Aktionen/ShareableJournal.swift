import Foundation
import LichtstandKit

/// Bereiche, die sich einzeln freigeben lassen.
public enum ShareArea: String, Codable, Sendable, CaseIterable {
    case sleep, recovery, load, stress, vitals, training, nutrition, journal, body
}

/// Journal, wie es die App verlassen darf. Entsteht nur über diesen Filter, `ReadContext` nimmt nichts anderes.
public struct ShareableJournal: Sendable {
    let tags: [JournalTag], entries: [JournalEntry], insights: [JournalInsight]
    /// Eigene, nicht freigegebene Einträge. Verborgene zählen auch hier nicht.
    let notShared: Int

    public init(tags: [JournalTag], entries: [JournalEntry], insights: [JournalInsight]) {
        let allowed = tags.filter(Self.isShared), ids = Set(allowed.map(\.id))
        self.tags = allowed
        self.entries = entries.filter { ids.contains($0.tagID) && $0.value.isFinite }
        // Der Satz nennt den Namen, den der Eintrag beim Rechnen hatte. Nach dem Umbenennen passt er nicht mehr.
        self.insights = insights.filter { insight in allowed.contains { $0.id == insight.tagID && $0.name == insight.tagName } }
        notShared = tags.filter { !Self.isShared($0) && !Self.isHidden($0) }.count
    }

    /// Ein mitgelieferter Eintrag mit geändertem Namen gilt als eigener.
    private static func isOwn(_ tag: JournalTag) -> Bool { tag.isCustom || !DefaultTags.all.contains { $0.id == tag.id && $0.name == tag.name } }
    static func isHidden(_ tag: JournalTag) -> Bool { isOwn(tag) && PrivateWords.hide(entryNamed: tag.name) }
    /// Eine Kennung in fremder Form ließe der Server nicht durch.
    static func isShared(_ tag: JournalTag) -> Bool { IDForm.tag.fits(tag.id) && (!isOwn(tag) || (tag.isShared && !isHidden(tag))) }

    /// „Krank gefühlt“ und „Schmerzen“: Persönliche Symptome bekommt der Assistent nicht zu lesen, auch nicht der Coach mit Sprachmodell.
    static let symptoms: Set<String> = ["illness", "pain"]
    func readable(in channel: ActionSpec.Channel) -> ShareableJournal {
        guard channel == .assistant else { return self }
        return ShareableJournal(kept: self) { !Self.symptoms.contains($0) }
    }
    private init(kept old: ShareableJournal, where isKept: (String) -> Bool) {
        tags = old.tags.filter { isKept($0.id) }; entries = old.entries.filter { isKept($0.tagID) }
        insights = old.insights.filter { isKept($0.tagID) }; notShared = old.notShared
    }
}
