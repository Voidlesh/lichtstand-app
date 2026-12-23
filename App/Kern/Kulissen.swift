import LichtstandUI
import SwiftUI

/// Himmel hinter der Übersicht, passend zu Wetter und Tageszeit. Läuft nach unten in das Graphit der Seite aus.
struct SkyBackdrop: View {
    /// SF Symbol des aktuellen Wetters, `nil` ohne Wetterdaten.
    let weather: String?
    let daytime: Daytime

    private var image: ImageResource {
        let sky = weather ?? ""
        if ["rain", "snow", "sleet", "drizzle", "fog", "bolt", "hail"].contains(where: sky.contains) || sky == "cloud.fill" { return daytime == .night ? .himmelNacht : .himmelBedeckt }
        switch daytime { case .night: return .himmelNacht; case .morning, .evening: return .himmelAbend; case .day: return .himmelKlar }
    }

    var body: some View { Backdrop(image: image, height: 480, shade: daytime == .night ? 0.05 : 0.34) }
}

/// Hügellandschaft hinter der Erholung.
struct LandscapeBackdrop: View {
    var body: some View { Backdrop(image: .landschaft, height: 460, shade: 0.24) }
}

private struct Backdrop: View {
    let image: ImageResource, height: CGFloat, shade: Double
    var body: some View {
        ZStack(alignment: .top) {
            Theme.page
            Color.clear.frame(height: height)
                .overlay { Image(image).resizable().scaledToFill() }.clipped()
                .overlay { Theme.page.opacity(shade) }
                .mask { LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.9), location: 0.35), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
        }.ignoresSafeArea().accessibilityHidden(true)
    }
}
