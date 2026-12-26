import LichtstandUI
import SwiftUI

extension View {
    /// Der einzige Weg zu einer Rückfrage. Ein `alert` nimmt die Farbe der Stelle an, an der er hängt: In einem Formular war „Abbrechen“ grün, daneben weiß.
    /// Hier hängt er an einem leeren Hintergrund mit eigener Farbe, und was sichtbar ist, behält seine.
    func rueckfrage<Actions: View, Message: View>(_ title: String, isPresented: Binding<Bool>, @ViewBuilder actions: @escaping () -> Actions, @ViewBuilder message: @escaping () -> Message) -> some View {
        background { Color.clear.alert(Text(verbatim: title), isPresented: isPresented, actions: actions, message: message).tint(Theme.text) }
    }

    func rueckfrage<Item, Actions: View, Message: View>(_ title: String, isPresented: Binding<Bool>, presenting item: Item?, @ViewBuilder actions: @escaping (Item) -> Actions,
                                                        @ViewBuilder message: @escaping (Item) -> Message) -> some View {
        background { Color.clear.alert(Text(verbatim: title), isPresented: isPresented, presenting: item, actions: actions, message: message).tint(Theme.text) }
    }
}
