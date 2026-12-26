import LichtstandKit
import LichtstandUI
import SwiftUI

/// Das offene Blatt mit seinem Tag: Bleibt es über Mitternacht offen, gehört die Antwort weiter zum alten Tag.
private struct EintragsZiel: Identifiable {
    let tag: JournalTag, day: DayKey
    var id: String { "\(tag.id) \(day)" }
}

/// Journal: Woche im Kopf, darunter die Einträge des gewählten Tages.
struct TagebuchView: View {
    @Environment(AppModel.self) private var model
    @State private var showManage = false
    @State private var showNew = false
    @State private var edited: EintragsZiel?
    @State private var hint: TagebuchHinweis?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    TagebuchWochenleiste()
                    VStack(alignment: .leading, spacing: Theme.Space.xl) { dayContent }
                        .padding(.horizontal, Theme.Space.l).padding(.top, 26).padding(.bottom, Theme.Space.xl)
                }
            }
            .pageBackground()
            .shownPage(.diary)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { barItems }
            .sheet(isPresented: $showManage) { TagebuchVerwaltenView() }
            .sheet(isPresented: $showNew) { TagebuchNeuView() }
            .sheet(item: $edited) { target in editor(target.tag, on: target.day) }
            .tagebuchHinweis($hint)
        }
    }

    @ToolbarContentBuilder private var barItems: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            NavigationLink { EinblickeView() } label: {
                // Aus einem `Label` macht die Kopfleiste nur das Symbol.
                HStack(spacing: 6) { Image(systemName: "sparkles").accessibilityHidden(true); Text("Einblicke") }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).fixedSize().padding(.horizontal, Theme.Space.xs)
            }
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            MehrMenu {
                Button("Einträge verwalten", systemImage: "slider.horizontal.3") { showManage = true }
                Button("Eigenen Eintrag anlegen", systemImage: "plus") { showNew = true }
            }
        }
    }

    @ViewBuilder private func editor(_ tag: JournalTag, on day: DayKey) -> some View {
        if case .scale = tag.input {
            let current = model.entry(tag.id, on: day)?.value
            TagebuchSkalaBlatt(name: tag.name, day: day, selected: current.map { Int($0) }, isMood: tag.id == model.moodTag?.id) { picked in
                model.setEntry(tag.id, on: day, value: picked.map { Double($0) })
            }
        } else {
            TagebuchMengeSheet(tag: tag, day: day)
        }
    }

    @ViewBuilder private var dayContent: some View {
        switch model.phase {
        case .loading:
            ProgressView(ganz: "Einträge werden geladen").frame(maxWidth: .infinity).padding(Theme.Space.xxl)
        case .failed(let message):
            EmptyNote(symbol: "exclamationmark.triangle", title: "Laden fehlgeschlagen", text: message, actionTitle: "Erneut versuchen") {
                Task { await model.refresh() }
            }
            entries
        case .ready:
            entries
        }
    }

    /// Eigene Einträge brauchen keine Messwerte und bleiben auch nach einem Ladefehler benutzbar.
    @ViewBuilder private var entries: some View {
        FremdeKarten(areas: [.journal, .nutrition])
        intro
        TagebuchGruppe(title: "Angeheftet") {
            TagebuchTrinken(day: model.selectedDay, hint: $hint)
            NavigationLink { ErnaehrungView() } label: {
                TagebuchReihe(emoji: "🥗", title: "Ernährung") { TagebuchWert(foodText); ArrowBox() }
            }
            .buttonStyle(.card)
            TagebuchGewicht(day: model.selectedDay, hint: $hint)
            if model.data.settings.cycle.isOn { ZyklusZeile(day: model.selectedDay) }
            ForEach(model.data.tags.filter { $0.isActive && $0.isPinned }) { tag in TagebuchZeile(tag: tag, day: model.selectedDay) { edited = EintragsZiel(tag: tag, day: model.selectedDay) } }
        }
        groups
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text.ganz(introTitle).font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            if model.selectedDay == .today {
                Text.ganz("Deine Antworten von heute fließen ab morgen in die Einblicke der letzten \(InsightProgress.window) Tage ein.")
                    .font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var introTitle: String {
        let day = model.selectedDay
        if day == .today { return "Heutige Einträge" }
        return day == DayKey.today.adding(-1) ? "Einträge von gestern" : "Einträge vom \(TagebuchDatum.short(day))"
    }

    private var foodText: String {
        let meals = model.meals(on: model.selectedDay)
        return meals.isEmpty ? "–" : "\(Format.number(meals.reduce(0) { $0 + $1.nutrients.kcal })) kcal"
    }

    @ViewBuilder private var groups: some View {
        let tags = model.data.tags.filter(\.isActive)
        if tags.isEmpty {
            EmptyNote(symbol: "list.bullet.clipboard", title: "Keine Einträge aktiv", text: "Wähle aus, was du festhalten willst.",
                      actionTitle: "Einträge auswählen") { showManage = true }
        } else {
            ForEach(JournalTag.Daypart.allCases, id: \.self) { part in
                group(part.title, tags.filter { !$0.isPinned && $0.daypart == part })
            }
            Button { showManage = true } label: { Label(ganz: "Einträge verwalten", systemImage: "slider.horizontal.3").labelStyle(ZeichenUeberText()) }
                .buttonStyle(TextButtonStyle()).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft)
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func group(_ title: String, _ tags: [JournalTag]) -> some View {
        if !tags.isEmpty {
            TagebuchGruppe(title: title) {
                ForEach(tags) { tag in TagebuchZeile(tag: tag, day: model.selectedDay) { edited = EintragsZiel(tag: tag, day: model.selectedDay) } }
            }
        }
    }
}
