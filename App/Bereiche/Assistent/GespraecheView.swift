import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Alle Gespräche mit Suche und Filter. Gedrückt halten oder wischen: anheften, umbenennen, löschen.
struct GespraecheView: View {
    @Environment(AppModel.self) private var model
    let open: (UUID) -> Void
    @State private var search: ConversationSearch?
    @State private var typed = ""
    @State private var filter = ConversationSearch.Filter.all
    @State private var renamed: Conversation?
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var name = ""
    @State private var doomed: Conversation?
    @State private var asksToDeleteUnreadable = false
    /// Check-ins, deren Gespräche einzeln dastehen.
    @State private var expanded: Set<UUID> = []

    private var stamps: [UUID] { [model.data.conversations.stamp, model.data.confidential.stamp] }

    var body: some View {
        let filters = search?.filters ?? [], active = filters.contains(filter) ? filter : .all
        // Ohne Suche und Filter stehen die Gespräche eines Check-ins zusammen, sonst verdeckten sie die anderen.
        let found = typed.isEmpty && active == .all ? search?.grouped ?? [] : search?.find(typed, active).map(ConversationSearch.Row.talk) ?? []
        VStack(spacing: 0) {
            // Über der Liste statt darin: Dort endeten die Kapseln am Seitenabstand statt am Bildschirmrand.
            if filters.count > 1 { PillPicker(filters, selection: $filter) { $0.rawValue }.padding(.horizontal, Theme.Space.l) }
            list(found, isBelowPills: filters.count > 1)
        }
        .lichtForm()
        .searchable(text: $typed, placement: .navigationBarDrawer(displayMode: .always), prompt: "Gespräche durchsuchen")
        .navigationTitle("Gespräche").navigationBarTitleDisplayMode(.inline)
        .onAppear { Gespraeche.shared.prune(model) }
        .onChange(of: stamps, initial: true) { search = ConversationSearch(model.data.talks) }
        .rueckfrage("Gespräch umbenennen", isPresented: shown($renamed), presenting: renamed) { talk in
            TextField(leise: "Name", text: $name)
            Button("Sichern") { let new = name; change(talk) { $0.rename(new) } }
            Button("Abbrechen", role: .cancel) { renamed = nil }
        } message: { _ in Text("Höchstens \(Conversation.longestTitle) Zeichen. Leer steht wieder die erste Frage da.") }
        .rueckfrage("Gespräch löschen?", isPresented: shown($doomed), presenting: doomed) { talk in
            Button("Löschen", role: .destructive) { Gespraeche.shared.delete(talk.id, model) }
            Button("Abbrechen", role: .cancel) { doomed = nil }
        } message: { talk in
            Text("„\(talk.shownTitle)“ wird auf diesem iPhone gelöscht. Was der Assistent eingetragen oder sich gemerkt hat, bleibt.\(talk.provider == .claude ? " " + SharedWithClaude.deletion : "")")
        }
    }

    /// Beobachtet, damit „Heute“ um Mitternacht zu „Gestern“ wird.
    private var today: DayKey { model.day }

    /// Ab so vielen steht da, dass bald das älteste wegfällt.
    private static let nearlyFull = ConversationList.most - 50

    private func list(_ found: [ConversationSearch.Row], isBelowPills: Bool) -> some View {
        List {
            unreadable
            if model.data.talks.isEmpty {
                if model.data.talks.unreadable == 0 { note(EmptyNote(symbol: "bubble.left.and.bubble.right", title: "Noch keine Gespräche", text: "Sobald du den Assistenten etwas fragst, findest du das Gespräch hier wieder.")) }
            } else {
                let count = model.data.conversations.all.count { $0.checkIn == nil }
                if count >= Self.nearlyFull, typed.isEmpty {
                    Label { Text.ganz("\(count) von \(ConversationList.most) Gesprächen. Sind es mehr, fällt das älteste weg. Angeheftete bleiben immer.") } icon: { Image(systemName: "info.circle") }.labelStyle(ZeichenUeberText())
                        .font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                if found.isEmpty { note(EmptyNote(symbol: "magnifyingglass", title: "Nichts gefunden", text: "Gesucht wird in Titeln, Fragen und Antworten.")) }
                ForEach(Abschnitt.all(found, today: today)) { section in
                    Section {
                        ForEach(section.rows) { found in
                            switch found {
                            case .talk(let talk): row(talk, hit: search?.excerpt(talk, typed))
                            case .runs(let runs): group(found.id, runs)
                            }
                        }
                    } header: { Text.ganz(section.title) }
                }
            }
        }
        .contentMargins(.top, isBelowPills ? Theme.Space.m : Theme.Space.s, for: .scrollContent).unterLeisteAusblenden(isBelowPills: isBelowPills)
    }

    @ViewBuilder private var unreadable: some View {
        let count = model.data.talks.unreadable
        if count > 0, typed.isEmpty {
            Section {
                ZeichenReihe(alignment: .firstTextBaseline) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention).accessibilityHidden(true)
                } content: {
                    Text.ganz(count == 1 ? "1 Gespräch kann diese Fassung der App nicht lesen. Es bleibt gespeichert." : "\(count) Gespräche kann diese Fassung der App nicht lesen. Sie bleiben gespeichert.")
                        .foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                }
                Button { asksToDeleteUnreadable = true } label: { FarbLabel("Nicht lesbare löschen", "trash.fill", Theme.alert) }.formularZeile()
                    .rueckfrage(count == 1 ? "Nicht lesbares Gespräch löschen?" : "Nicht lesbare Gespräche löschen?", isPresented: $asksToDeleteUnreadable) {
                        Button("Löschen", role: .destructive) { Gespraeche.shared.deleteUnreadable(model) }
                        Button("Abbrechen", role: .cancel) { asksToDeleteUnreadable = false }
                    } message: { Text("Das lässt sich nicht rückgängig machen. Eine neuere Fassung der App könnte sie vielleicht noch lesen.") }
            }
            .listRowBackground(Theme.card)
        }
    }

    private func note(_ note: EmptyNote) -> some View { note.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden) }

    private func shown(_ item: Binding<Conversation?>) -> Binding<Bool> { Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }) }

    private func change(_ talk: Conversation, _ edit: @escaping (inout Conversation) -> Void) { model.update(\.talks, recompute: false) { $0.change(talk.id, edit) } }

    // MARK: Zeile

    /// Alle Gespräche eines Check-ins, der neueste zuerst. Antippen klappt sie auf.
    @ViewBuilder private func group(_ id: UUID, _ runs: [Conversation]) -> some View {
        let isOpen = expanded.contains(id), isUnread = runs.contains(where: \.isUnread), title = model.data.checkIns[id: id]?.title ?? runs[0].shownTitle
        Button { if isOpen { expanded.remove(id) } else { expanded.insert(id) } } label: {
            HStack(spacing: Theme.Space.m) {
                FarbSymbol(symbol: "bell.fill", color: Theme.load)
                VStack(alignment: .leading, spacing: 2) {
                    Text.ganz(title).font(.body.weight(isUnread ? .semibold : .regular)).foregroundStyle(Theme.text)
                    // In den beiden größten Schriften ist „10 Gespräche“ breiter als die Zeile und bräche mitten im Wort.
                    Text.ganz("Check-in, \(runs.count)\(typeSize > .accessibility3 ? " " : "\u{A0}")Gespräche", spoken: "Check-in, \(runs.count) Gespräche").font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if isUnread { Circle().fill(Theme.accent).frame(width: 10, height: 10).accessibilityHidden(true) }
                Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
            }
            .padding(.vertical, Theme.Space.xs).contentShape(.rect).accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain).formularZeile().listRowBackground(Theme.card)
        .accessibilityValue([isUnread ? "Ungelesen" : nil, isOpen ? "Aufgeklappt" : "Zugeklappt"].compactMap { $0 }.joined(separator: ", ")).accessibilityIdentifier("check-in-gruppe")
        if isOpen {
            ForEach(runs) { row($0, hit: nil, group: title) }
            if runs.count >= ConversationList.mostRuns {
                Text.ganz("Von jedem Check-in bleiben die letzten \(ConversationList.mostRuns) Gespräche. Angeheftete bleiben immer.").font(.footnote).foregroundStyle(Theme.textSoft)
                    .fixedSize(horizontal: false, vertical: true).listRowBackground(Theme.card)
            }
        }
    }

    private func row(_ talk: Conversation, hit: String?, group: String? = nil) -> some View {
        Button { open(talk.id) } label: { GespraechZeile(talk: talk, hit: hit, today: today, group: group) }
            .buttonStyle(.plain).formularZeile().listRowBackground(Theme.card)
            .contextMenu {
                Button(talk.isPinned ? "Lösen" : "Anheften", systemImage: talk.isPinned ? "pin.slash" : "pin") { pin(talk) }
                Button("Umbenennen", systemImage: "pencil") { rename(talk) }
                Button("Löschen", systemImage: "trash", role: .destructive) { doomed = talk }.tint(Theme.alert)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                // Ohne die Rolle: Sonst verschwände die Zeile schon vor der Rückfrage.
                Button("Löschen", systemImage: "trash") { doomed = talk }.tint(Theme.alert)
                Button("Umbenennen", systemImage: "pencil") { rename(talk) }.tint(Theme.cardStrong)
            }
            .swipeActions(edge: .leading) { Button(talk.isPinned ? "Lösen" : "Anheften", systemImage: talk.isPinned ? "pin.slash" : "pin") { pin(talk) }.tint(Theme.accent) }
    }

    private func pin(_ talk: Conversation) { change(talk) { $0.isPinned.toggle() } }
    private func rename(_ talk: Conversation) { name = talk.shownTitle; renamed = talk }

    /// Angeheftet, Heute, Gestern, Letzte 7 Tage, Früher.
    private struct Abschnitt: Identifiable {
        let title: String, rows: [ConversationSearch.Row]
        var id: String { title }

        @MainActor static func all(_ rows: [ConversationSearch.Row], today: DayKey) -> [Abschnitt] {
            let titles = ["Angeheftet", "Heute", "Gestern", "Letzte 7 Tage", "Früher"]
            let groups = Dictionary(grouping: rows) { row -> String in
                let talk = row.newest
                if talk.isPinned { return titles[0] }
                let day = DayKey(talk.updated)
                return day >= today ? titles[1] : day == today.adding(-1) ? titles[2] : day > today.adding(-7) ? titles[3] : titles[4]
            }
            return titles.compactMap { title in groups[title].map { Abschnitt(title: title, rows: $0) } }
        }
    }
}

private struct GespraechZeile: View {
    let talk: Conversation
    /// Wo das gesuchte Wort steht, wenn nicht im Titel.
    let hit: String?, today: DayKey
    /// Name der aufgeklappten Gruppe. Darin heißen alle gleich, dort unterscheidet sie der Zeitpunkt.
    var group: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            // Eingerückt bis zum Namen der Gruppe, in sehr großer Schrift zählt jeder Punkt Breite.
            if group == nil { FarbSymbol(symbol: symbol, color: color) } else { Color.clear.frame(width: typeSize.isAccessibilitySize ? Theme.Space.xs : 30, height: 1).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(group == nil ? talk.shownTitle : moment).font(.body.weight(talk.isUnread ? .semibold : .regular)).foregroundStyle(Theme.text)
                if let hit { Text.ganz(hit).font(.footnote).foregroundStyle(Theme.text) }
                if let second = group == nil ? detail : talk.shownTitle == group ? nil : talk.shownTitle { Text.ganz(second).font(.footnote).foregroundStyle(Theme.textSoft) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            if talk.isUnread { Circle().fill(Theme.accent).frame(width: 10, height: 10).accessibilityHidden(true) }
        }
        .padding(.vertical, Theme.Space.xs).contentShape(.rect)
        .accessibilityElement(children: .combine).accessibilityValue(talk.isUnread ? "Ungelesen" : "")
    }

    private var symbol: String {
        if talk.isConfidential { return "eye.slash.fill" }
        if case .checkIn = talk.origin { return "bell.fill" }
        return "bubble.left.fill"
    }

    /// Die Glocke ist überall orange, wie bei der Gruppe und in der Liste der Check-ins.
    private var color: Color {
        if talk.isConfidential { return Theme.textFaint }
        if case .checkIn = talk.origin { return Theme.load }
        return Theme.sleep
    }

    private var moment: String {
        let day = DayKey(talk.updated)
        return "\(day == today ? "Heute" : day == today.adding(-1) ? "Gestern" : KoerperText.weekdayDate(day)), \(Format.clock(talk.updated))"
    }

    private var detail: String {
        let day = DayKey(talk.updated), time = Format.clock(talk.updated)
        let when = day == today ? time : KoerperText.date(day)
        guard let end = talk.expires else { return when }
        let left = max(1, Int((end.timeIntervalSince(Gespraeche.now) / 60).rounded(.up)))
        return "\(when) · verschwindet in \(left > 90 ? "\(Int((Double(left) / 60).rounded())) Stunden" : left == 1 ? "1 Minute" : "\(left) Minuten")"
    }
}

extension View {
    /// Punkt oben rechts: Eine Antwort ist noch ungelesen. Für VoiceOver sagt es die Beschriftung daneben.
    func ungelesen(_ isOn: Bool) -> some View {
        overlay(alignment: .topTrailing) {
            if isOn { Circle().fill(Theme.accent).frame(width: 10, height: 10).overlay { Circle().stroke(Theme.page, lineWidth: 2) }.offset(x: 3, y: -3).accessibilityHidden(true) }
        }
    }
}
