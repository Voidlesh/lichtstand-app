import AVFoundation
import ImageIO
import LichtstandAktionen
import SwiftUI
import UIKit

/// Verkleinertes Foto zum Schätzen. Wird neu kodiert, damit weder Ort noch Aufnahmedaten mitgehen, und lebt nur im Arbeitsspeicher.
struct EssenFoto: Identifiable {
    let id = UUID()
    let image: UIImage
    let jpeg: Data

    /// Längere Kante in Pixeln. Reicht zum Erkennen und hält Übertragung und Kosten klein.
    private static let maximumSide: CGFloat = 1568

    /// Sehr unruhige Bilder sind auch verkleinert noch zu groß für den Server, dann wird stärker gepackt.
    private init?(small image: UIImage) {
        let sizes = [0.8, 0.6, 0.4, 0.2].lazy.compactMap { image.jpegData(compressionQuality: $0) }
        guard let jpeg = sizes.first(where: { $0.count <= OutgoingPhoto.largestSize }) else { return nil }
        self.image = image
        self.jpeg = jpeg
    }

    /// Aus der Mediathek. Liest gleich verkleinert, damit große Fotos den Speicher nicht füllen.
    init?(data: Data) {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.maximumSide
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        self.init(small: UIImage(cgImage: picture))
    }

    /// Von der Kamera.
    init?(photo: UIImage) {
        let width = photo.size.width * photo.scale, height = photo.size.height * photo.scale
        guard width > 0, height > 0 else { return nil }
        let factor = min(1, Self.maximumSide / max(width, height))
        let size = CGSize(width: (width * factor).rounded(), height: (height * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }
        self.init(small: small)
    }
}

/// Kamera des Systems für ein einzelnes Foto. `nil`, wenn abgebrochen wurde.
struct EssenFotoKamera: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    /// Fragt beim ersten Mal nach dem Zugriff.
    static func isAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    @MainActor final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
