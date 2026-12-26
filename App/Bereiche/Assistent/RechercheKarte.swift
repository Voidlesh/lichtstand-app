import Accessibility
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Ziel beim Rollen: das Feld mit der Frage für die Suche.
struct RechercheFeld: Hashable { let id: UUID }

/// „Im Netz suchen“ in einer Antwort: die Frage zum Ändern, die Suche und was sie ergab. Text von fremden Seiten steht nur hier.
struct RechercheKarte: View {
    @Environment(AppModel.self) private var model
    let talk: CoachGespraech, id: UUID, card: ResearchCard
    @State private var showsSetup = false
    /// Getipptes, das noch nicht gesichert ist.
    @State private var isUnsaved = false
    /// Der Server meldet sich erst am Ende. Nach einer Weile sagt die Karte, dass das normal ist.
    @State private var isLong = false
    /// Warnungen über dem Feld, die VoiceOver schon angesagt hat.
    @State private var heard: [String]?
    /// Bis zum Ende einer Sperre wird nur einmal gewartet und danach neu gezeichnet.
    @State private var now = Gespraeche.now
    @FocusState private var isTyping: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            switch card.state {
            case .open, .cut, .failed, .nothing: editor
            case .searching: searching
            case .declined: declined
            case .found(let findings): RechercheErgebnis(question: card.question, findings: findings, help: help)
            }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(featured: card.state == .open)
        .accessibilityElement(children: .contain).accessibilityIdentifier("recherche")
        .sheet(isPresented: $showsSetup) { ClaudeEinrichtung() }
        .onChange(of: card.state) { if let spoken { AccessibilityNotification.Announcement(spoken).post() } }
        .task(id: warnings) {
            guard card.isEditable else { return }
            // Was schon mit der Karte erschien, liest VoiceOver im Vorbeigehen.
            guard let known = heard else { heard = warnings; return }
            // Erst, wenn das Tippen kurz ruht, und jede Warnung nur beim Erscheinen.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            heard = warnings
            let new = warnings.filter { !known.contains($0) }
            if !new.isEmpty { AccessibilityNotification.Announcement(new.joined(separator: " ")).post() }
        }
        .onChange(of: isTyping) {
            if isTyping { talk.editedResearch = id } else { endTyping(); keep() }
        }
        .onChange(of: scenePhase) { if scenePhase == .active { now = Gespraeche.now } else { keep() } }
        .task(id: card.problem?.resetsAt) {
            now = Gespraeche.now
            guard let end = card.problem?.pause(at: now) else { return }
            await Gespraeche.wait(until: end)
            if !Task.isCancelled { now = Gespraeche.now }
        }
        .onDisappear { endTyping(); keep() }
        .task(id: card.isSearching) {
            isLong = false
            guard card.isSearching else { return }
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { isLong = true }
        }
    }

    /// Ein anderes Feld kann den Platz schon übernommen haben.
    private func endTyping() { if talk.editedResearch == id { talk.editedResearch = nil } }
    private func keep() { if isUnsaved { isUnsaved = false; talk.save(model) } }

    // MARK: Frage

    private var question: Binding<String> {
        Binding(get: { card.question }, set: { new in
            guard new != card.question else { return }
            isUnsaved = true
            talk.change(research: id) { $0.type(new) }
        })
    }
    /// Die Eingabetaste schließt die Tastatur. Eingefügte Umbrüche werden zu Leerzeichen, so ginge die Frage auch hinaus.
    private func tidy(_ old: String, _ new: String) {
        guard new.contains("\n") else { return }
        let isDone = new.count == old.count + 1 && new.filter { $0 != "\n" } == old
        talk.change(research: id) { $0.type(isDone ? old : new.replacingOccurrences(of: "\n", with: " ")) }
        if isDone { isTyping = false }
    }
    private var tooMany: Int { ResearchQuestion.excess(card.question) }
    private static let personal = "Das klingt nach einer persönlichen Angabe. Nimm sie heraus, wenn sie hierbleiben soll."
    /// Was im Gespräch bei Claude hierbliebe, bleibt auch hier.
    private var hold: ResearchQuestion.Hold? { RegelCoach.researchHold(card.question, model: model) }
    private var holdText: String? {
        switch hold {
        case .period: "Fragen zum Zyklus gehen an keine KI. Ändere die Frage, dann kannst du suchen."
        case .reading: "Werte zu Blutzucker und Blutdruck gehen an keine KI. Nimm sie aus der Frage, dann kannst du suchen."
        case .report, nil: nil
        }
    }
    private var isPersonal: Bool { hold == .report || PersonalHint.applies(to: card.question, values: PersonalHint.values(model.record(model.day), model.output.days[model.day])) }

    /// Was beim Tippen neben dem Feld erscheint.
    private var warnings: [String] {
        guard card.isEditable else { return [] }
        return [soundsUrgent ? QuestionTopic.hint : nil, holdText, holdText == nil && isPersonal ? Self.personal : nil, tooMany > 0 ? "Die Frage ist zu lang." : nil].compactMap { $0 }
    }

    /// Was VoiceOver sagt, sobald sich der Zustand ändert, bei einem Fehler mit dem Grund.
    private var spoken: String? {
        switch card.state {
        case .open, .declined, .cut: nil
        case .searching: "Sucht im Netz"
        case .failed: status ?? "Die Suche hat nicht geklappt"
        case .nothing: urgent + (status ?? "")
        case .found(let findings): "\(urgent)Aus dem Netz: \(findings.paragraphs.joined(separator: " "))"
        }
    }

    @ViewBuilder private var editor: some View {
        head("Im Netz suchen", "Vorschlag vom Assistenten")
        help
        if let status { hint(status) }
        if let holdText { hint(holdText) } else if isPersonal { hint(Self.personal) }
        TextField(leise: "Frage für die Suche", text: question, axis: .vertical).lineLimit(1...40).font(.body).foregroundStyle(Theme.text).submitLabel(.done).focused($isTyping)
            .onChange(of: card.question) { old, new in tidy(old, new) }
            .accessibilityIdentifier("recherche-frage")
            .padding(Theme.Space.m).frame(minHeight: 50).background(Theme.track, in: .rect(cornerRadius: Theme.Radius.row, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous).strokeBorder(isTyping ? Theme.textSoft : Theme.line, lineWidth: 1) }
            .tippKasten($isTyping)
            .id(RechercheFeld(id: id))
        if tooMany > 0 { hint(tooMany == 1 ? "Ein Zeichen zu viel. Kürze die Frage." : "\(tooMany) Zeichen zu viel. Kürze die Frage.") }
        if let text = prospect.text {
            if prospect.isPossible { Text.ganz(text).font(.subheadline).foregroundStyle(Theme.textSoft) } else { hint(text) }
        }
        if needsSetup {
            Button { showsSetup = true } label: { Text.ganz(card.problem?.code == .noConsent ? "Zustimmung ansehen" : ServerZugang.shared.codeTitle) }.buttonStyle(.main)
        } else if card.emergency == nil { go.buttonStyle(.main) } else { go.buttonStyle(GleicherKnopf()) }
        Button { isTyping = false; talk.decline(research: id, model) } label: { Text.ganz("Nicht suchen") }.buttonStyle(GleicherKnopf())
    }

    /// Eine Quelle für den Satz über dem Knopf und dafür, ob er geht.
    private var prospect: ResearchProspect {
        ResearchProspect(isDemo: model.isServerBlocked, canContinue: talk.maySearch(model), isHeld: holdText != nil, isPersonal: isPersonal)
    }

    private var go: some View {
        Button { isTyping = false; talk.search(id, isCleared: hold == .report, model) } label: { Text.ganz(hold == .report ? "Trotzdem suchen" : "Suchen") }
            .disabled(RegelCoach.research(card.question, isCleared: hold == .report, model: model) == nil || !prospect.isPossible || card.problem?.pause(at: now) != nil)
    }

    /// Erst die Zustimmung oder der Code, vorher ginge jede Suche ins Leere. Ist beides da, steht wieder „Suchen“ da.
    private var needsSetup: Bool { [.unauthorized, .noConsent].contains(card.problem?.code) && !ServerZugang.shared.isReady && prospect.canContinue }

    /// Wie der letzte Versuch endete.
    private var status: String? {
        switch card.state {
        case .cut: "Die Suche wurde nicht fertig."
        case .nothing: "Dazu gibt es keine Quelle, die sich hier zeigen lässt." + (needsHelp ? "" : " Stell die Frage anders.")
        case .failed where card.problem?.isOver(at: now) == true: nil
        case .failed: needsSetup || ![.unauthorized, .noConsent].contains(card.problem?.code) ? card.problem?.researchText() : nil
        default: nil
        }
    }

    /// Klingt die Frage nach einem Notfall oder verwies Claude bei der Suche auf Hilfe, steht sie über allem, vor der Suche und danach.
    @ViewBuilder private var help: some View {
        if needsHelp { Notrufblock(note: QuestionTopic.hint, calls: HelpLine.allCases, main: card.emergency?.mainLines ?? []) }
    }
    private var needsHelp: Bool { card.needsHelp || soundsUrgent }
    private var soundsUrgent: Bool { QuestionTopic.needsHelpFirst(card.question) }
    /// Was VoiceOver vor dem Ergebnis sagt, wenn Claude auf Hilfe verwies.
    private var urgent: String { card.needsHelp ? QuestionTopic.hint + " " : "" }

    // MARK: Übrige Zustände

    @ViewBuilder private var searching: some View {
        head("Sucht im Netz", nil)
        help
        Text.ganz("„\(card.question)“").font(.subheadline).foregroundStyle(Theme.textSoft)
        ProgressView().tint(Theme.textSoft).frame(maxWidth: .infinity).accessibilityLabel("Sucht im Netz")
        if isLong { Text.ganz("Das kann länger als eine halbe Minute dauern. Du kannst inzwischen weiterfragen.").font(.footnote).foregroundStyle(Theme.textSoft) }
        Button { talk.stopSearch(id, model) } label: { Text.ganz("Abbrechen") }.buttonStyle(GleicherKnopf())
    }

    @ViewBuilder private var declined: some View {
        head("Nicht im Netz gesucht", nil)
        help
        Button { talk.reopen(research: id, model) } label: { Text.ganz("Doch suchen").font(.subheadline.weight(.semibold)).underline().foregroundStyle(Theme.text) }
            .buttonStyle(TextButtonStyle(alignment: .leading)).padding(.vertical, -Theme.Space.s).padding(.leading, typeSize.isAccessibilitySize ? 0 : RechercheKopf.textEdge)
    }

    private func head(_ title: String, _ note: String?) -> some View { RechercheKopf(title: title, note: note) }

    private func hint(_ text: String) -> some View {
        ZeichenReihe(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention).accessibilityHidden(true)
        } content: {
            Text.ganz(text).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline).accessibilityElement(children: .combine)
    }
}

/// Weltkugel in Blau: So sieht im Gespräch nur aus, was mit dem Netz zu tun hat.
private struct RechercheKopf: View {
    let title: String, note: String?
    private static let globe: CGFloat = 40
    /// Linker Rand des Titels, neben der Weltkugel.
    static let textEdge = globe + Theme.Space.m

    var body: some View {
        ZeichenReihe {
            Image(systemName: "globe").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.water)
                .frame(width: Self.globe, height: Self.globe).background(Theme.water.opacity(0.16), in: .circle).accessibilityHidden(true)
        } content: {
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(title).font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                if let note { Text.ganz(note).font(.footnote).foregroundStyle(Theme.textSoft) }
            }
            .frame(maxWidth: .infinity, minHeight: Self.globe, alignment: .leading)
        }
    }
}

/// Text und Quellen von fremden Seiten. Alles ist reiner Text, nur die Quellen lassen sich antippen.
private struct RechercheErgebnis<Help: View>: View {
    let question: String, findings: WebFindings, help: Help
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        RechercheKopf(title: "Aus dem Netz", note: "„\(question)“")
        help
        ForEach(findings.paragraphs.indices, id: \.self) { index in
            paragraph(findings.paragraphs[index])
        }
        if findings.isCut { Text.ganz("Das Ergebnis war länger und ist hier gekürzt.").font(.footnote).foregroundStyle(Theme.textSoft) }
        Divider().overlay(Theme.line)
        Text.ganz("Quellen").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 0) { ForEach(findings.sources, id: \.address) { row($0) } }
        if findings.hidden > 0 {
            Text.ganz(findings.hidden == 1 ? "Eine weitere Quelle wird hier nicht gezeigt." : "\(findings.hidden) weitere Quellen werden hier nicht gezeigt.").font(.footnote).foregroundStyle(Theme.textSoft)
        }
        Text.ganz("Zusammengefasst von Claude aus fremden Seiten, nicht aus deinen Werten. Kein Ersatz für ärztlichen Rat.").font(.footnote).foregroundStyle(Theme.textSoft)
    }

    /// Aufzählungen rücken ein wie im Gespräch, der Text bleibt reiner Text.
    private func paragraph(_ text: String) -> some View {
        let line = AnswerLine.split(text).first, isLarge = typeSize.isAccessibilitySize
        // In sehr großer Schrift nähme der Einzug zu viel Breite.
        let words = isLarge ? line?.marker.map { "\($0) \(line?.text ?? "")" } ?? text : line?.text ?? text
        return HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            if let marker = line?.marker, !isLarge { Text.ganz(marker).foregroundStyle(Theme.textSoft).accessibilityHidden(marker == "•") }
            Text.ganz(words).lineSpacing(4).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline).accessibilityElement(children: .combine)
    }

    /// Der Name der Seite steht ganz und zuerst da: An ihm erkennt man, wohin es geht.
    private func row(_ source: WebSource) -> some View {
        let isUnnamed = source.title == source.address.host
        return Button { openURL(source.address.url) } label: {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text.ganz(isUnnamed ? source.address.hostForDisplay : source.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    if !isUnnamed { Text.ganz(source.address.hostForDisplay).font(.footnote.weight(.medium)).foregroundStyle(Theme.water) }
                    if !source.address.shownPath.isEmpty { Text.ganz(source.address.pathForDisplay).font(.caption).foregroundStyle(Theme.textFaint) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
            }
            .padding(.vertical, Theme.Space.s).tapArea()
        }
        .buttonStyle(.plain).accessibilityLabel(isUnnamed ? source.address.host : "\(source.title), \(source.address.host)")
        .accessibilityHint("Öffnet die Seite").accessibilityIdentifier("quelle")
    }
}

