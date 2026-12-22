import LichtstandUI
import SwiftUI

/// Knöpfe oben rechts auf jeder Hauptseite: Schnelleintrag, Falter, Einstellungen.
struct HauptToolbar: ToolbarContent {
    init() {}
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            HauptToolbarKnopf(sheet: .schnellEintrag, title: "Schnell eintragen")
            HauptToolbarKnopf(sheet: .falter, title: "Falter fragen")
            HauptToolbarKnopf(sheet: .einstellungen, title: "Einstellungen")
        }
    }
}

private struct HauptToolbarKnopf: View {
    let sheet: AppRouter.Sheet, title: String
    @Environment(AppRouter.self) private var router

    var body: some View {
        Button { router.sheet = sheet } label: {
            switch sheet {
            case .schnellEintrag: Image(systemName: "plus")
            case .falter: MothMark().frame(width: 26, height: 26)
            case .einstellungen: Image(systemName: "gearshape")
            }
        }
        .accessibilityLabel(title)
    }
}
