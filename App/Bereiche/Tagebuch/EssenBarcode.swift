import AVFoundation
import LichtstandKit
import LichtstandUI
import SwiftUI
import Vision
import VisionKit

private enum EssenScanStand: Equatable {
    case checking, scanning, looking(String), notFound(String), failed(String), denied, unsupported
}

/// Jede Suche hat eine eigene Kennung, sonst startet dieselbe Nummer kein zweites Mal.
private struct EssenCodeAnfrage: Equatable {
    let code: String
    let id = UUID()
}

/// Barcode mit der Kamera lesen oder von Hand eingeben.
struct EssenBarcodeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let found: (Food) -> Void
    @State private var state = EssenScanStand.checking
    @State private var manual = ""
    @State private var request: EssenCodeAnfrage?

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Space.l) {
                stage.frame(maxWidth: .infinity, maxHeight: .infinity)
                manualEntry
            }
            .padding(Theme.Space.l)
            .pageBackground(Theme.food, strength: 0.14)
            .navigationTitle("Barcode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
            .task { await prepare() }
            .task(id: request) { await lookUp() }
        }
    }

    @ViewBuilder private var stage: some View {
        switch state {
        case .checking:
            ProgressView(ganz: "Kamera wird vorbereitet")
        case .scanning:
            EssenKamera(found: { value in
                if state == .scanning { start(value) }
            }, failed: { message in state = .failed(message) })
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
            .accessibilityLabel("Kamerabild. Halte den Barcode ins Bild.")
        case .looking(let value):
            ProgressView(ganz: "Suche \(value)")
        case .notFound(let value):
            EmptyNote(symbol: "questionmark.circle", title: "Unbekannter Barcode",
                      text: "Zu \(value) gibt es keinen Eintrag. Du kannst das Lebensmittel selbst anlegen.",
                      actionTitle: "Noch einmal scannen") { rescan() }
        case .failed(let message):
            EmptyNote(symbol: "exclamationmark.triangle", title: "Das hat nicht geklappt", text: message, actionTitle: "Noch einmal") { rescan() }
        case .denied:
            EmptyNote(symbol: "camera", title: "Kein Kamerazugriff",
                      text: "Erlaube die Kamera in den Einstellungen oder gib die Nummer unten ein.", actionTitle: "Einstellungen öffnen") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case .unsupported:
            EmptyNote(symbol: "camera", title: "Scannen nicht möglich", text: "Gib die Nummer unter dem Barcode unten ein.")
        }
    }

    private var manualEntry: some View {
        HStack {
            TextField(leise: "Nummer eingeben", text: $manual)
                .keyboardType(.numberPad)
                .foregroundStyle(Theme.text)
                .padding(.horizontal, Theme.Space.l)
                .frame(minHeight: 44)
                .background(Theme.card, in: .capsule)
                .overlay { Capsule().strokeBorder(Theme.line, lineWidth: 1) }
                .tippKasten()
            Button { start(manual.trimmingCharacters(in: .whitespaces)) } label: {
                Text("Suchen").font(.headline).foregroundStyle(canSearch ? Theme.onAccent : Theme.textFaint)
                    .padding(.horizontal, 18).frame(minHeight: 44)
                    .background(canSearch ? Theme.food : Theme.cardStrong, in: .capsule).contentShape(.capsule)
            }
            .buttonStyle(.card)
            .disabled(!canSearch)
        }
    }

    private var canSearch: Bool { manual.trimmingCharacters(in: .whitespaces).count >= 8 }

    private var cameraState: EssenScanStand {
        guard DataScannerViewController.isSupported else { return .unsupported }
        if AVCaptureDevice.authorizationStatus(for: .video) != .authorized { return .denied }
        return DataScannerViewController.isAvailable ? .scanning : .unsupported
    }

    private func prepare() async {
        if DataScannerViewController.isSupported, AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .video)
        }
        if state == .checking { state = cameraState }
    }

    private func start(_ value: String) {
        state = .looking(value)
        request = EssenCodeAnfrage(code: value)
    }

    private func rescan() {
        request = nil
        state = cameraState
    }

    private func lookUp() async {
        guard let code = request?.code else { return }
        do {
            let food = try await FoodSearch.barcode(code)
            guard !Task.isCancelled else { return }
            if let food { found(food) } else { state = .notFound(code) }
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed(error.localizedDescription)
        }
    }
}

private struct EssenKamera: UIViewControllerRepresentable {
    let found: (String) -> Void
    let failed: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(found: found, failed: failed) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        guard !scanner.isScanning else { return }
        do {
            try scanner.startScanning()
        } catch {
            let message = error.localizedDescription
            let report = failed
            Task { @MainActor in report(message) }
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void
        let failed: (String) -> Void

        init(found: @escaping (String) -> Void, failed: @escaping (String) -> Void) {
            self.found = found
            self.failed = failed
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let barcode) = item, let value = barcode.payloadStringValue {
                    found(value)
                    return
                }
            }
        }

        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            failed(error.localizedDescription)
        }
    }
}
