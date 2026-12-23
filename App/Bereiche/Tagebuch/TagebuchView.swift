import LichtstandKit
import LichtstandUI
import SwiftUI

struct TagebuchView: View {
    @Environment(AppModel.self) private var model
    @State private var showManage = false
    @State private var amountTag: JournalTag?
    @State private var hint: TagebuchHinweis?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    Text("Tagebuch").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                    TagebuchWochenleiste()
                    dayContent
                }
                .padding(Theme.Space.l)
            }
            .nightBackground(Theme.sleep)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { HauptToolbar() }
            .sheet(isPresented: $showManage) { TagebuchVerwaltenView() }
            .sheet(item: $amountTag) { tag in TagebuchMengeSheet(tag: tag, day: model.selectedDay) }
            .tagebuchHinweis($hint)
        }
    }

    @ViewBuilder private var dayContent: some View {
        switch model.phase {
        case .loading:
            ProgressView("Einträge werden geladen").frame(maxWidth: .infinity).padding(Theme.Space.xxl)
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
        SectionHeader(TagebuchDatum.title(model.selectedDay))
        TagebuchTrinken(day: model.selectedDay, hint: $hint)
        TagebuchGewicht(day: model.selectedDay, hint: $hint)
        TagebuchVerweise()
        groups
    }

    private var activeTags: [JournalTag] { model.data.tags.filter(\.isActive) }

    @ViewBuilder private var groups: some View {
        let tags = activeTags
        if tags.isEmpty {
            EmptyNote(symbol: "list.bullet.clipboard", title: "Keine Einträge aktiv", text: "Wähle aus, was du festhalten willst.",
                      actionTitle: "Einträge auswählen") { showManage = true }
        } else {
            group("Angeheftet", tags.filter(\.isPinned))
            ForEach(JournalTag.Daypart.allCases, id: \.self) { part in
                group(part.title, tags.filter { !$0.isPinned && $0.daypart == part })
            }
            Button("Einträge verwalten", systemImage: "slider.horizontal.3") { showManage = true }
                .buttonStyle(.glass)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func group(_ title: String, _ tags: [JournalTag]) -> some View {
        if !tags.isEmpty {
            SectionHeader(title)
            VStack(spacing: 0) {
                ForEach(tags) { tag in
                    TagebuchZeile(tag: tag, day: model.selectedDay) { amountTag = tag }
                    if tag.id != tags.last?.id { Divider().overlay(Theme.line) }
                }
            }
            .glassCard(padding: Theme.Space.m)
        }
    }
}

/// Wege zu Ernährung und Einblicken.
private struct TagebuchVerweise: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Bei Bedienungshilfen-Schriftgrößen untereinander, sonst brechen die Titel mitten im Wort um.
    private var layout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.Space.m)) : AnyLayout(HStackLayout(spacing: Theme.Space.m))
    }

    var body: some View {
        GlassEffectContainer(spacing: Theme.Space.m) {
            layout {
                NavigationLink { ErnaehrungView() } label: { tile("Ernährung", "fork.knife", foodText) }
                NavigationLink { EinblickeView() } label: { tile("Einblicke", "sparkles", insightText) }
            }
            .buttonStyle(.plain)
        }
    }

    private var foodText: String {
        let meals = model.meals(on: model.selectedDay)
        if meals.isEmpty { return "Noch nichts gegessen" }
        let kcal = meals.reduce(0) { $0 + $1.nutrients.kcal }
        return "\(Format.number(kcal)) kcal"
    }

    private var insightText: String {
        let count = model.output.insights.count
        if count == 0 { return "Was wirkt bei dir?" }
        return count == 1 ? "1 Zusammenhang" : "\(count) Zusammenhänge"
    }

    private func tile(_ title: String, _ symbol: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Theme.sleep).accessibilityHidden(true)
            Text(title).font(.headline).foregroundStyle(Theme.text)
            Text(text).font(.footnote).foregroundStyle(Theme.textSoft)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .glassCard(interactive: true)
        .accessibilityElement(children: .combine)
    }
}
