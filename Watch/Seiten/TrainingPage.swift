import LichtstandKit
import LichtstandUI
import SwiftUI

struct TrainingPage: View {
    @State private var list: ChoiceList?

    enum ChoiceList: String, Identifiable { case strength, endurance, ball, more; var id: String { rawValue } }

    var body: some View {
        VStack(spacing: 6) {
            PageTitle("Training")
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    tile("Kraft", "dumbbell.fill") { list = .strength }
                    tile("Ausdauer", "figure.run") { list = .endurance }
                }
                GridRow {
                    tile("Ballsport", "sportscourt.fill") { list = .ball }
                    tile("Weitere", "figure.mixed.cardio") { list = .more }
                }
            }
        }
        .pageInset()
        .sheet(item: $list) { ChoiceSheet(list: $0) }
        #if DEBUG
        .onAppear { if Pruefansicht.training == .auswahl { list = .strength } }
        #endif
    }

    private func tile(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.title3).foregroundStyle(Theme.load).frame(height: 26)
                Text(title).font(.footnote).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 58, maxHeight: .infinity)
            .contentShape(.rect(cornerRadius: Theme.Radius.small))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Theme.card).interactive(), in: .rect(cornerRadius: Theme.Radius.small))
    }
}

private struct ChoiceSheet: View {
    let list: TrainingPage.ChoiceList
    @Environment(WatchModel.self) private var model
    @Environment(TrainingRunner.self) private var runner
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                switch list {
                case .strength: strength
                case .endurance: ForEach(TrainingChoice.endurance) { row($0) }
                case .ball: ForEach(TrainingChoice.ball) { row($0) }
                case .more: ForEach(TrainingChoice.more) { row($0) }
                }
            }
            .navigationTitle(title)
        }
    }

    private var title: String {
        switch list { case .strength: "Kraft"; case .endurance: "Ausdauer"; case .ball: "Ballsport"; case .more: "Weitere" }
    }

    @ViewBuilder private var strength: some View {
        let routines = (model.state?.routines ?? []).filter { !$0.blocks.isEmpty }
        ForEach(routines) { routine in
            row(.strength(routine), detail: routine.blocks.count == 1 ? "1 Übung" : "\(routine.blocks.count) Übungen")
        }
        row(.freeStrength, detail: "Nur Puls und Zeit")
        if routines.isEmpty {
            Text("Routinen legst du am iPhone unter Training an. Sie erscheinen danach hier.")
                .font(.footnote).foregroundStyle(Theme.textSoft).listRowBackground(Color.clear)
        }
    }

    private func row(_ choice: TrainingChoice, detail: String? = nil) -> some View {
        Button {
            dismiss()
            Task { await runner.start(choice) }
        } label: {
            HStack(spacing: Theme.Space.s) {
                Image(systemName: choice.symbol).foregroundStyle(Theme.load).frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.title).foregroundStyle(Theme.text)
                    if let detail { Text(detail).font(.caption2).foregroundStyle(Theme.textSoft) }
                }
            }.frame(minHeight: 44)
        }
    }
}
