import LichtstandUI
import SwiftUI

// In einem selbst gezeichneten Kasten reagiert von allein nur die Textzeile, nicht der Rand darum. Diese Zusätze öffnen das Feld überall.

private struct Eingabekasten: ViewModifier {
    let focus: FocusState<Bool>.Binding
    func body(content: Content) -> some View { content.contentShape(.rect).onTapGesture { focus.wrappedValue = true } }
}

/// Für Felder, deren Seite nicht wissen muss, ob jemand schreibt.
private struct EigenerEingabekasten: ViewModifier {
    @FocusState private var isFocused: Bool
    func body(content: Content) -> some View { content.focused($isFocused).modifier(Eingabekasten(focus: $isFocused)) }
}

extension View {
    /// Der ganze Kasten eines Eingabefelds öffnet es. Steht nach Polster, Rahmen und Hintergrund.
    func tippKasten(_ focus: FocusState<Bool>.Binding) -> some View { modifier(Eingabekasten(focus: focus)) }
    func tippKasten() -> some View { modifier(EigenerEingabekasten()) }

    /// Dasselbe für ein Feld, das allein in einer Formularzeile steht: Der Abstand zum Rand gehört dann zum Feld statt zur Liste.
    func tippZeile(_ focus: FocusState<Bool>.Binding) -> some View { zeilenrand().tippKasten(focus).listRowInsets(EdgeInsets()) }
    func tippZeile() -> some View { zeilenrand().tippKasten().listRowInsets(EdgeInsets()) }
    private func zeilenrand() -> some View { padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.m).frame(minHeight: 44) }
}
