import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import PhotosUI
import SwiftUI
import UIKit

/// Ein Foto, das mit der nächsten Frage hinausgeht: klein, ohne Ort und Aufnahmedaten, nur im Arbeitsspeicher.
struct Fotoanhang: Identifiable, Equatable {
    let id = UUID()
    let image: UIImage, photo: OutgoingPhoto

    init?(_ small: EssenFoto?) {
        guard let small, let photo = OutgoingPhoto(small.jpeg) else { return nil }
        image = small.image; self.photo = photo
    }
    /// Zurück im Eingabefeld, nachdem die Frage nicht hinausging.
    init?(_ photo: OutgoingPhoto) {
        guard let image = UIImage(data: photo.jpeg) else { return nil }
        self.image = image; self.photo = photo
    }
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// Hinter dem Plus: Foto aufnehmen oder auswählen. Geht das nicht, stehen hier der Grund und andere Wege.
struct FotoBlatt: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Fotos, die schon im Gespräch stecken.
    let used: Int
    let attach: (Fotoanhang) -> Void, leave: (ServerProblem.Remedy) -> Void
    @State private var server = ServerZugang.shared
    @State private var picked: PhotosPickerItem?
    @State private var isReading = false
    @State private var isUnreadable = false
    @State private var isDenied = false
    @State private var showsCamera = false
    @State private var contentHeight: CGFloat = 0
    @State private var headHeight: CGFloat = 0
    @State private var barHeight: CGFloat = 0

    /// So hoch wie der Inhalt, sonst endete der Text beim Öffnen mitten im Satz.
    private var detents: Set<PresentationDetent> {
        typeSize.isAccessibilitySize ? [.large] : contentHeight > 0 && barHeight > 0 ? [.height(contentHeight + headHeight + barHeight)] : [.medium]
    }

    private var isFull: Bool { used >= CoachQuestion.mostPhotos }
    private var isUsedUp: Bool { server.account?.photosLeft == 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    if isFull {
                        note(ServerProblem(.photosFull).text())
                        ways([.newChat, .describe, .byHand])
                    } else if isUsedUp {
                        note(ServerProblem(.photoLimit).text())
                        ways([.describe, .byHand])
                    } else {
                        if isUnreadable {
                            note("Dieses Foto ließ sich nicht lesen. Nimm ein anderes, beschreib dein Essen oder trag es selbst ein.")
                            ways([.describe, .byHand])
                        }
                        if isDenied { denied }
                        sources
                        // Ohne ein weiteres Foto gäbe es hierzu nichts zu beachten.
                        reports
                        Text.ganz("Claude bekommt das Foto mit deiner Frage und mit jeder weiteren in diesem Gespräch. Lichtstand verkleinert es, entfernt Ort und Aufnahmedaten und speichert es nicht. Achte darauf, was sonst darauf zu sehen ist.")
                            .font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding([.horizontal, .top], Theme.Space.l).padding(.bottom, Theme.Space.xl)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.top }) { headHeight = $0 }
            .scrollBounceBehavior(.basedOnSize)
            .unterLeisteAusblenden().untenFest { Notrufzeile.talk.onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { barHeight = $0 } }
            .pageBackground(Theme.sleep)
            .navigationTitle("Foto anhängen").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        .blattHoehe(detents)
        .task { await server.loadAccount() }
        .task(id: picked) { await readPicked() }
        .fullScreenCover(isPresented: $showsCamera) {
            EssenFotoKamera { image in
                showsCamera = false
                if let image { take(EssenFoto(photo: image)) }
            }
            .ignoresSafeArea()
        }
    }

    // MARK: Woher

    private var hasCamera: Bool {
        #if DEBUG
        if Probefoto.deniesCamera { return true }
        #endif
        return EssenFotoKamera.isAvailable
    }

    private var sources: some View {
        VStack(spacing: 0) {
            if hasCamera {
                Button { openCamera() } label: { row("Foto aufnehmen", "camera.fill") }.buttonStyle(.plain)
                Divider().overlay(Theme.line).padding(.leading, Theme.Space.l)
            }
            picker
        }
        .disabled(isReading).glassCard(padding: 0)
    }

    @ViewBuilder private var picker: some View {
        #if DEBUG
        if Probefoto.isOn {
            Button { take(Probefoto.next()?.photo) } label: { row("Foto auswählen", "photo.fill") }.buttonStyle(.plain)
        } else { systemPicker }
        #else
        systemPicker
        #endif
    }

    private var systemPicker: some View {
        PhotosPicker(selection: $picked, matching: .images) { row(isReading ? "Foto wird gelesen" : "Foto auswählen", "photo.fill") }.buttonStyle(.plain)
    }

    private func row(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: Theme.Space.m) {
            if isReading, symbol == "photo.fill" { ProgressView().frame(width: 28) } else { Image(systemName: symbol).foregroundStyle(Theme.accent).frame(width: 28).accessibilityHidden(true) }
            Text.ganz(title).font(.body.weight(.medium)).foregroundStyle(Theme.text).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.s).frame(minHeight: 56).contentShape(.rect)
    }

    private func openCamera() {
        Task {
            var isAllowed = false
            #if DEBUG
            if !Probefoto.deniesCamera { isAllowed = await EssenFotoKamera.isAllowed() }
            #else
            isAllowed = await EssenFotoKamera.isAllowed()
            #endif
            isDenied = !isAllowed; showsCamera = isAllowed
        }
    }

    private func readPicked() async {
        guard let picked else { return }
        isReading = true
        let data = try? await picked.loadTransferable(type: Data.self)
        let small = await Task.detached(priority: .userInitiated) { data.flatMap { EssenFoto(data: $0) } }.value
        isReading = false
        guard !Task.isCancelled else { return }
        self.picked = nil      // damit dasselbe Foto noch einmal gewählt werden kann
        take(small)
    }

    private func take(_ small: EssenFoto?) {
        guard let new = Fotoanhang(small) else { isUnreadable = true; return }
        isUnreadable = false
        attach(new)
    }

    // MARK: Hinweise

    /// Steht bei jeder Auswahl da: Was auf einem Befund steht, soll nie zu Claude.
    private var reports: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label { Text.ganz("Bitte keine Befunde fotografieren.").fontWeight(.semibold).foregroundStyle(Theme.text) } icon: { Image(systemName: "hand.raised.fill").foregroundStyle(Theme.attention) }.labelStyle(ZeichenUeberText())
            Text.ganz("Lichtstand wertet keine Laborbefunde aus. Laborwerte trägst du unter Körper selbst ein, sie bleiben auf deinem iPhone.").font(.footnote).foregroundStyle(Theme.textSoft)
        }
        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
    }

    private var denied: some View {
        VStack(alignment: .leading, spacing: 0) {
            note("Lichtstand darf die Kamera nicht benutzen. Erlaube sie in den iPhone-Einstellungen oder wähle ein Foto aus.")
            Button { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } } label: {
                Text.ganz("Einstellungen öffnen").font(.subheadline.weight(.semibold)).underline().foregroundStyle(Theme.text)
            }
            .buttonStyle(TextButtonStyle(alignment: .leading))
        }
    }

    private func note(_ text: String) -> some View {
        Label { Text.ganz(text).foregroundStyle(Theme.text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }.labelStyle(ZeichenUeberText())
            .font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func ways(_ remedies: [ServerProblem.Remedy]) -> some View {
        VStack(spacing: Theme.Space.s) { ForEach(remedies, id: \.title) { remedy in Button(ganz: remedy.title) { leave(remedy) }.buttonStyle(GleicherKnopf()) } }
    }
}

/// Das angehängte Foto über dem Eingabefeld, darunter Vorschläge, was damit geschehen soll.
struct AnhangLeiste: View {
    let attached: Fotoanhang
    let showsQuestions: Bool, isDisabled: Bool
    let ask: (PhotoQuestion) -> Void, remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.m) {
                Image(uiImage: attached.image).resizable().scaledToFill().frame(width: 52, height: 52).clipShape(.rect(cornerRadius: 14, style: .continuous)).accessibilityHidden(true)
                Text.ganz("Foto angehängt").font(.subheadline.weight(.medium)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.textSoft).tapSquare()
                }
                .buttonStyle(.plain).accessibilityLabel("Foto entfernen")
            }
            .padding(Theme.Space.xs).glassEffect(.regular, in: .rect(cornerRadius: 18)).padding(.horizontal, Theme.Space.l)
            if showsQuestions { questions }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain).accessibilityIdentifier("anhang")
    }

    private var questions: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.s) {
                    ForEach(PhotoQuestion.allCases, id: \.self) { question in
                        Button { ask(question) } label: {
                            Label(question.rawValue, systemImage: question.symbol).lineLimit(1).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text).padding(.horizontal, Theme.Space.xs).frame(minHeight: 32)
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.horizontal, Theme.Space.l)
            }
        }
        .scrollIndicators(.hidden).disabled(isDisabled)
    }
}

private extension PhotoQuestion {
    var symbol: String { switch self { case .meal: "fork.knife"; case .menu: "menucard"; case .fridge: "refrigerator"; case .plan: "calendar" } }
}

/// Das Foto über der Frage, zu der es gehört. Nach einem Neustart und nach dem Wechsel in ein anderes Gespräch ist es weg, und das steht dann da.
struct FotoImGespraech: View {
    static let lost = "Foto nicht mehr vorhanden"
    let photo: OutgoingPhoto?
    @State private var image: UIImage?

    var body: some View {
        if let photo {
            // Feste Größe von Anfang an, sonst spränge das Gespräch beim Rollen.
            Color.clear.frame(width: 168, height: 126)
                .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
                .background(Theme.cardStrong).clipShape(.rect(cornerRadius: 22, style: .continuous))
                .task { if image == nil { image = await UIImage(data: photo.jpeg)?.byPreparingThumbnail(ofSize: CGSize(width: 672, height: 672)) } }
        } else {
            Label(ganz: Self.lost, systemImage: "photo").labelStyle(ZeichenUeberText()).font(.footnote).foregroundStyle(Theme.textSoft).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
        }
    }
}
