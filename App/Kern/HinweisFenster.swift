import LichtstandUI
import SwiftUI
import UIKit

/// Zeigt Hinweise in einem eigenen Fenster über allem. Ein `alert` an der Hauptansicht erscheint nicht, solange ein Blatt
/// oder das laufende Training darüber liegt.
@MainActor
enum HinweisFenster {
    private static var window: UIWindow?

    /// `false`, wenn gerade keine sichtbare Szene da ist; dann später noch einmal versuchen.
    static func show(_ text: String, onClose: @escaping @MainActor () -> Void) -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) else { return false }
        let root = UIViewController(), before = scene.keyWindow
        let new = UIWindow(windowScene: scene)
        new.windowLevel = .alert
        new.overrideUserInterfaceStyle = .dark
        new.tintColor = UIColor(Theme.recovery)
        new.backgroundColor = .clear
        new.rootViewController = root
        new.isHidden = false
        window = new
        let alert = UIAlertController(title: "Hinweis", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Verstanden", style: .default) { _ in
            window?.isHidden = true; window = nil
            // Sonst entscheidet iOS, welches Fenster die Eingaben bekommt, und ein Textfeld öffnet vielleicht keine Tastatur.
            before?.makeKey()
            onClose()
        })
        root.present(alert, animated: true)
        return true
    }
}
