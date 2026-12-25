import LichtstandUI
import SwiftUI
import UIKit

/// Zeigt Hinweise in einem eigenen Fenster über allem. Ein `alert` an der Hauptansicht erscheint nicht, solange ein Blatt
/// oder das laufende Training darüber liegt.
@MainActor
enum HinweisFenster {
    private static var window: UIWindow?

    /// `open`: führt zu dem, worum es geht. Der Knopf „Ansehen“ fehlt, solange ein Blatt offen ist: Es ginge dabei zu, samt ungesicherter Eingaben.
    /// `false`, wenn gerade keine sichtbare Szene da ist; dann später noch einmal versuchen.
    static func show(_ text: String, title: String? = nil, open: (@MainActor () -> Void)? = nil, onClose: @escaping @MainActor () -> Void) -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) else { return false }
        let isCovered = scene.windows.contains { $0.rootViewController?.presentedViewController != nil }
        let root = UIViewController(), before = scene.keyWindow
        let new = UIWindow(windowScene: scene)
        new.windowLevel = .alert
        new.overrideUserInterfaceStyle = .dark
        new.tintColor = UIColor(Theme.recovery)
        new.backgroundColor = .clear
        new.rootViewController = root
        new.isHidden = false
        window = new
        let alert = UIAlertController(title: title ?? "Hinweis", message: text, preferredStyle: .alert)
        func close() {
            window?.isHidden = true; window = nil
            // Sonst entscheidet iOS, welches Fenster die Eingaben bekommt, und ein Textfeld öffnet vielleicht keine Tastatur.
            before?.makeKey()
            onClose()
        }
        if let open, !isCovered {
            alert.addAction(UIAlertAction(title: "Später", style: .cancel) { _ in close() })
            // Ohne `preferredAction`: Sonst füllt iOS den Knopf mit der hellen Farbe, und die weiße Schrift darauf ist kaum zu lesen.
            alert.addAction(UIAlertAction(title: "Ansehen", style: .default) { _ in close(); open() })
        } else { alert.addAction(UIAlertAction(title: "Verstanden", style: .default) { _ in close() }) }
        root.present(alert, animated: true)
        return true
    }
}
