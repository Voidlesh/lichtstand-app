import Foundation
import LichtstandKit

/// Der Lauf eines Check-ins: ein eigenes Gespräch, dessen erste Frage die Aufgabe ist. Danach gelten die normalen Regeln.
enum CheckInRun {
    /// Steht vor der Aufgabe, wörtlich wie in `Vertrag/beispiele/anfrage-check-in.json`.
    static let lead = "[Check-in: Diese Aufgabe hat sich die Person für jetzt vorgenommen. In dieser Antwort ändert die App nichts. Passt eine Änderung, schlag sie in Worten vor und frag, ob du sie machen sollst.]"
    static let changesNothing = ActionFailure.conflict(.init("In einem Check-in ändert die App nichts, schlag es in Worten vor und frag, ob du es machen sollst.", user: "In einem Check-in ändert die App von sich aus nichts. Möchtest du es, schreib es darunter."))
    /// In vertraulichen Gesprächen: Was dort entsteht, bliebe sonst dauerhaft.
    static let isClosed = ActionFailure.conflict(.init("Dieses Gespräch ist vertraulich, hier legt die App keine Check-ins an und löscht keine. Sag das kurz.", user: "In vertraulichen Gesprächen ändere ich keine Check-ins. Das geht in den Einstellungen unter „Check-ins“."))
}
