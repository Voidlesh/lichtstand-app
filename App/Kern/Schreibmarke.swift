import LichtstandUI
import SwiftUI
import UIKit

/// Wo in einem mehrzeiligen Feld gerade geschrieben wird. SwiftUI sagt das nicht und rollt auch nicht nach, wenn das Feld beim Tippen wächst.
@MainActor
enum Schreibmarke {
    private typealias Field = UIView & UITextInput

    /// Höhe des Textes im Feld und untere Kante der Zeile mit der Schreibmarke, von der Oberkante des Textes aus. `nil`: Niemand schreibt.
    static var line: (field: CGFloat, end: CGFloat)? {
        guard let field = active, let caret = caret(in: field) else { return nil }
        return (field.bounds.height, caret.maxY - field.bounds.minY)
    }

    /// Rollt die Seite, bis die Zeile frei liegt. `margin`: so viel Abstand nach unten, dort kann ein Übergang liegen.
    static func reveal(margin: CGFloat, isAnimated: Bool) {
        guard let field = active, let caret = caret(in: field), let page = page(around: field) else { return }
        let line = field.convert(caret, to: page), shown = page.bounds.inset(by: page.adjustedContentInset)
        var top = page.contentOffset.y
        if line.maxY + margin > shown.maxY { top += line.maxY + margin - shown.maxY } else if line.minY < shown.minY { top -= shown.minY - line.minY }
        let last = page.contentSize.height + page.adjustedContentInset.bottom - page.bounds.height
        top = max(min(top, last), -page.adjustedContentInset.top)
        if abs(top - page.contentOffset.y) > 1 { page.setContentOffset(CGPoint(x: page.contentOffset.x, y: top), animated: isAnimated) }
    }

    private static func caret(in field: any Field) -> CGRect? {
        guard let end = field.selectedTextRange?.end else { return nil }
        let caret = field.caretRect(for: end)
        return caret.isNull || caret.isInfinite || caret.height <= 0 ? nil : caret
    }

    private static var active: (any Field)? {
        for scene in UIApplication.shared.connectedScenes {
            guard let scene = scene as? UIWindowScene else { continue }
            for window in scene.windows { if let found = responder(in: window) { return found as? any Field } }
        }
        return nil
    }

    private static func responder(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view }
        for child in view.subviews { if let found = responder(in: child) { return found } }
        return nil
    }

    /// Die rollende Seite um das Feld. Das Feld rollt oft auch selbst.
    private static func page(around field: UIView) -> UIScrollView? {
        var next = field.superview
        while let view = next {
            if let page = view as? UIScrollView { return page }
            next = view.superview
        }
        return nil
    }
}

private struct SchreibzeileSichtbar: ViewModifier {
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.onChange(of: text) {
            Task {
                // Erst muss das Feld seine neue Höhe haben.
                try? await Task.sleep(for: .milliseconds(100))
                Schreibmarke.reveal(margin: Theme.Space.xl, isAnimated: !reduceMotion)
            }
        }
    }
}

extension View {
    /// Für lange Texte auf einer rollenden Seite, etwa im Gedächtnis oder als Aufgabe eines Check-ins. Die kurzen Notizen im Training haben es nicht. Die Zeile, in der jemand schreibt, bleibt beim Tippen über Tastatur und Leiste.
    func schreibzeileSichtbar(_ text: String) -> some View { modifier(SchreibzeileSichtbar(text: text)) }
}
