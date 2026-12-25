import Accessibility
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// „Im Netz suchen“ in einer Antwort: die Frage zum Ändern, die Suche und was sie ergab. Text von fremden Seiten steht nur hier.
struct RechercheKarte: View {
    @Environment(AppModel.self) private var model
    let talk: CoachGespraech, id: UUID, card: ResearchCard
    @State private var showsSetup = false
    /// Getipptes, das noch nicht gesichert ist.
    @State private var isUnsaved = false
    /// Der Server meldet sich erst am Ende. Nach einer Weile sagt die Karte, dass das normal ist.
    @State private var isLong = false
    @FocusState private var isTyping: Bool
    @Environment(\.scenePhase) private var scenePhase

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
        .onChange(of: card.state) { if let text = card.state.spoken { AccessibilityNotification.Announcement(text).post() } }
        .onChange(of: isTyping) { if !isTyping { keep() } }
        .onChange(of: scenePhase) { if scenePhase != .active { keep() } }
        .onDisappear { keep() }
        .task(id: card.isSearching) {
            isLong = false
            guard card.isSearching else { return }
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { isLong = true }
        }
    }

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
    private var tooMany: Int { card.question.trimmingCharacters(in: .whitespacesAndNewlines).count - ResearchQuestion.longest }
    private var isPersonal: Bool { PersonalHint.applies(to: card.question, values: PersonalHint.values(model.record(model.day), model.output.days[model.day])) }

    @ViewBuilder private var editor: some View {
        head("Im Netz suchen", "Vorschlag vom Assistenten")
        help
        if let status { hint(status) }
        if isPersonal { hint("Klingt nach einer persönlichen Angabe") }
        TextField(leise: "Frage für die Suche", text: question, axis: .vertical).lineLimit(1...40).font(.body).foregroundStyle(Theme.text).submitLabel(.done).focused($isTyping)
            .onChange(of: card.question) { old, new in tidy(old, new) }
            .accessibilityIdentifier("recherche-frage")
            .padding(Theme.Space.m).frame(minHeight: 50).background(Theme.track, in: .rect(cornerRadius: Theme.Radius.row, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous).strokeBorder(isTyping ? Theme.textSoft : Theme.line, lineWidth: 1) }
        if tooMany > 0 { hint(tooMany == 1 ? "Ein Zeichen zu viel. Kürze die Frage." : "\(tooMany) Zeichen zu viel. Kürze die Frage.") }
        Text.ganz("Nur diese Frage geht an die Suche, ohne deine Werte. Lies sie vorher durch.").font(.subheadline).foregroundStyle(Theme.textSoft)
        if model.isServerBlocked { hint("Mit Beispieldaten geht nichts ins Netz.") }
        if needsSetup {
            Button { showsSetup = true } label: { Text.ganz(card.problem?.code == .noConsent ? "Zustimmung ansehen" : ServerZugang.shared.codeTitle) }.buttonStyle(.main)
        } else {
            Button { isTyping = false; talk.search(id, model) } label: { Text.ganz("Suchen") }
                .buttonStyle(.main).disabled(ResearchQuestion(card.question) == nil || model.isServerBlocked)
        }
        Button { isTyping = false; talk.decline(research: id, model) } label: { Text.ganz("Nicht suchen") }.buttonStyle(GleicherKnopf())
    }

    /// Erst die Zustimmung oder der Code, vorher ginge jede Suche ins Leere. Ist beides da, steht wieder „Suchen“ da.
    private var needsSetup: Bool { [.unauthorized, .noConsent].contains(card.problem?.code) && !ServerZugang.shared.isReady && !model.isServerBlocked }

    /// Wie der letzte Versuch endete.
    private var status: String? {
        switch card.state {
        case .cut: "Die Suche wurde nicht fertig, weil die App beendet wurde."
        case .nothing: "Dazu kam kein Ergebnis mit einer Quelle, die sich zeigen lässt. Frag anders."
        case .failed: needsSetup || ![.unauthorized, .noConsent].contains(card.problem?.code) ? card.problem?.researchText() : nil
        default: nil
        }
    }

    /// Klingt die Frage nach einem Notfall, steht die Hilfe über allem, vor der Suche und danach.
    @ViewBuilder private var help: some View {
        if QuestionTopic.needsHelpFirst(card.question) { Notrufblock(note: QuestionTopic.hint, calls: HelpLine.allCases) }
    }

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
        Button { talk.reopen(research: id, model) } label: { Text.ganz("Doch suchen").font(.subheadline.weight(.semibold)).underline().foregroundStyle(Theme.text) }
            .buttonStyle(TextButtonStyle(alignment: .leading)).padding(.vertical, -Theme.Space.s)
    }

    private func head(_ title: String, _ note: String?) -> some View { RechercheKopf(title: title, note: note) }

    private func hint(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention).accessibilityHidden(true)
            Text.ganz(text).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline).accessibilityElement(children: .combine)
    }
}

/// Weltkugel in Blau: So sieht im Gespräch nur aus, was mit dem Netz zu tun hat.
private struct RechercheKopf: View {
    let title: String, note: String?
    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Image(systemName: "globe").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.water)
                .frame(width: 40, height: 40).background(Theme.water.opacity(0.16), in: .circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(title).font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                if let note { Text.ganz(note).font(.footnote).foregroundStyle(Theme.textSoft) }
            }
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        }
    }
}

/// Text und Quellen von fremden Seiten. Alles ist reiner Text, nur die Quellen lassen sich antippen.
private struct RechercheErgebnis<Help: View>: View {
    let question: String, findings: WebFindings, help: Help
    @Environment(\.openURL) private var openURL

    var body: some View {
        RechercheKopf(title: "Aus dem Netz", note: "„\(question)“")
        help
        ForEach(findings.paragraphs.indices, id: \.self) { index in
            Text.ganz(findings.paragraphs[index]).font(.subheadline).lineSpacing(4).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
        }
        if findings.isCut { Text.ganz("Das Ergebnis war länger und ist hier gekürzt.").font(.footnote).foregroundStyle(Theme.textSoft) }
        Divider().overlay(Theme.line)
        Text.ganz("Quellen").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 0) { ForEach(findings.sources, id: \.address) { row($0) } }
        Text.ganz("Zusammengefasst von Claude aus fremden Seiten, nicht aus deinen Werten. Kein Ersatz für ärztlichen Rat.").font(.footnote).foregroundStyle(Theme.textSoft)
    }

    /// Der Name der Seite steht ganz und zuerst da: An ihm erkennt man, wohin es geht.
    private func row(_ source: WebSource) -> some View {
        Button { openURL(source.address.url) } label: {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text.ganz(source.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    Text.ganz(source.address.host).font(.footnote.weight(.medium)).foregroundStyle(Theme.water)
                    if !source.address.shownPath.isEmpty { Text.ganz(source.address.shownPath).font(.caption).foregroundStyle(Theme.textFaint) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
            }
            .padding(.vertical, Theme.Space.s).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel("\(source.title), \(source.address.host)")
        .accessibilityHint("Öffnet die Seite in Safari").accessibilityIdentifier("quelle")
    }
}

private extension ResearchCard.State {
    /// Was VoiceOver sagt, sobald sich etwas tut.
    var spoken: String? {
        switch self {
        case .open, .declined: nil
        case .searching: "Sucht im Netz"
        case .cut: nil
        case .failed: "Die Suche hat nicht geklappt"
        case .nothing: "Kein Ergebnis mit Quelle"
        case .found(let findings): "Aus dem Netz: \(findings.paragraphs.joined(separator: " "))"
        }
    }
}
