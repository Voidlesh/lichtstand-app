import LichtstandUI
import SwiftUI

/// Drei Punkte oben rechts auf einer Hauptseite. Die Einstellungen stehen immer am Ende, davor die Punkte der Seite.
struct MehrMenu<Items: View>: View {
    @ViewBuilder let items: () -> Items
    @Environment(AppRouter.self) private var router
    var body: some View {
        Menu("Mehr", systemImage: "ellipsis") {
            items()
            Divider()
            Button("Einstellungen", systemImage: "gearshape") { router.sheet = .einstellungen }
        }
    }
}

/// Runder Knopf mit den Anfangsbuchstaben, öffnet Profil und Einstellungen.
struct ProfilKnopf: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    private var initials: String {
        model.data.profile.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
    var body: some View {
        Button { router.sheet = .einstellungen } label: {
            Group {
                if initials.isEmpty { Image(systemName: "person.fill").font(.system(size: 14)) } else { Text(initials).font(.system(size: 13, weight: .semibold)) }
            }
            .foregroundStyle(Theme.text).frame(width: 33, height: 33).background(Theme.cardStrong, in: .circle)
        }
        .accessibilityLabel("Einstellungen")
    }
}

struct HauptToolbar: ToolbarContent {
    var body: some ToolbarContent { ToolbarItem(placement: .topBarTrailing) { MehrMenu {} } }
}
