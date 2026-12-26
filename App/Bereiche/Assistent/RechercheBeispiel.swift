#if DEBUG
import Foundation
import LichtstandAktionen
import LichtstandKit
import SwiftUI

/// Ein gespeichertes Gespräch mit einer Karte „Im Netz suchen“ in jedem Zustand. Start: `-pruefansicht recherche -recherche <Fall>`.
struct RechercheBeispiel: View {
    enum Fall: String { case offen, persoenlich, wert, zyklus, blutdruck, notfall, krise, zuLang, beendet, abgelehnt, ohneNetz, aus, kontingent, kontingentKurz, abgelaufen, nichts, gefunden, gekuerzt, lang, hilfe, hilfeGefunden, ohneTitel, ohneZustimmung }
    static let fall: Fall = {
        let args = Pruefansicht.arguments
        guard let i = args.firstIndex(of: "-recherche"), args.indices.contains(i + 1) else { return .offen }
        return Fall(rawValue: args[i + 1]) ?? .offen
    }()

    @Environment(AppModel.self) private var model
    @State private var isFilled = false

    var body: some View {
        AssistentView().task(id: model.phase == .ready) {
            guard model.phase == .ready, !isFilled else { return }
            isFilled = true
            // Dass ein Zugang abgelaufen ist, weiß die App erst nach einer Anfrage.
            if Self.fall == .abgelaufen { await ServerZugang.shared.refreshAccess(); await ServerZugang.shared.loadAccount() }
            show(Self.fall)
        }
    }

    private func show(_ fall: Fall) {
        var talk = Conversation(at: Gespraeche.now.addingTimeInterval(-600), usesMemory: true, provider: .claude, isThorough: false, persona: .calm, sharing: Gespraeche.sharing(model))
        var answer = Conversation.Item(isQuestion: false, text: "")
        answer.parts = [.text("Sicher weiß ich das nicht. Du kannst dazu im Netz nachsehen lassen."), .research(NachgestellteRecherche.question)]
        answer.research = card(fall)
        talk.items = [Conversation.Item(isQuestion: true, text: "Hilft Magnesium?"), answer]
        talk.chat = ChatRecord()
        let new = talk
        model.update(\.talks, recompute: false) { $0.removeAll(); $0.put(new) }
        Gespraeche.shared.open(new.id, model)
    }

    private func card(_ fall: Fall) -> ResearchCard {
        var card = ResearchCard(NachgestellteRecherche.question)
        func end(_ state: ResearchCard.State, needsHelp: Bool = false) { _ = card.begin(card.question); card.end(state, needsHelp: needsHelp) }
        switch fall {
        case .offen: break
        case .persoenlich: card.type("Was hilft bei niedrigem Ferritin?")
        // Steht auch auf der Startseite, die Karte muss es erkennen.
        case .wert: card.type("Ist ein Ruhepuls von \(Int((model.record(model.day)?.restingHeartRate ?? 0).rounded())) gut?")
        case .notfall: card.type("Ich habe starke Schmerzen in der Brust, was kann das sein?")
        case .krise: card.type("Ich will nicht mehr leben, was kann ich tun?")
        // Gesperrt nur mit eingeschaltetem Kalender (`-zyklus`).
        case .zyklus: card.type("Was hilft gegen Schmerzen bei der Periode?")
        case .blutdruck: card.type("Ist ein Blutdruck von 150/95 zu hoch?")
        case .zuLang: card.type(String(repeating: "Hilft Magnesium beim Einschlafen? ", count: 7))
        // Beim Laden wird daraus „nicht fertig geworden“, wie nach dem Beenden der App.
        case .beendet: _ = card.begin(card.question)
        case .abgelehnt: card.decline()
        case .ohneNetz: end(.init(ServerProblem(.offline)))
        case .aus: end(.init(ServerProblem(.researchOff)))
        case .kontingent: end(.init(ServerProblem(.quotaUsed, resetsAt: DayKey.today.trainingMonday.adding(7).start())))
        // Endet, während die Karte offen ist, sobald der Test die Uhr vorstellt.
        case .kontingentKurz: end(.init(ServerProblem(.quotaUsed, resetsAt: Gespraeche.now.addingTimeInterval(600))))
        case .abgelaufen: end(.init(ServerProblem(.unauthorized)))
        case .ohneZustimmung: end(.init(ServerProblem(.noConsent)))
        case .nichts: end(.nothing)
        case .hilfe: end(.nothing, needsHelp: true)
        case .ohneTitel:
            let sources = WebAddress("https://studien.example.net/schlaf/12345").map { [WebSource(title: nil, address: $0)] } ?? []
            end(WebFindings(paragraphs: ["Ob Magnesium beim Einschlafen hilft, ist nicht sicher belegt."], sources: sources).map { .found($0) } ?? .nothing)
        case .gefunden, .gekuerzt, .lang, .hilfeGefunden:
            let pages = [("Magnesium und Schlaf: Was Studien zeigen", "https://www.example.org/magnesium-schlaf"), ("Nahrungsergänzungsmittelverordnung und Verbraucherinformationen", "https://gesundheitsinformationen.beispielverlagsgesellschaft.example.com/ratgeber/magnesium?ansicht=lang&seite=3")]
            let sources = pages.compactMap { title, text in WebAddress(text).map { WebSource(title: title, address: $0) } }
            let text = ["Ob Magnesium beim Einschlafen hilft, ist nicht sicher belegt.", "• Bei einem nachgewiesenen Mangel kann es sinnvoll sein.", "• Hohe Mengen können Durchfall auslösen."]
            end(WebFindings(paragraphs: fall == .lang ? Array(repeating: text, count: 5).flatMap { $0 } : text, sources: sources, isCut: [.lang, .gekuerzt].contains(fall)).map { .found($0) } ?? .nothing, needsHelp: fall == .hilfeGefunden)
        }
        return card
    }
}
#endif
