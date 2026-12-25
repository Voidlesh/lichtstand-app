// swift-tools-version: 6.0
import PackageDescription

// Schichten: LichtstandKit (reine Rechnung, läuft auch unter Linux) <- LichtstandAktionen (Aktionen für
// Assistent und eigene KI, auch Linux), LichtstandUI (SwiftUI) und LichtstandHealth (HealthKit). Der Rechenkern kann UI und HealthKit nicht importieren.
let package = Package(
    name: "LichtstandKit",
    defaultLocalization: "de",
    platforms: [.iOS("26.0"), .watchOS("26.0"), .macOS("15.0")],
    products: [
        .library(name: "LichtstandKit", targets: ["LichtstandKit"]),
        .library(name: "LichtstandAktionen", targets: ["LichtstandAktionen"]),
        .library(name: "LichtstandUI", targets: ["LichtstandUI"]),
        .library(name: "LichtstandHealth", targets: ["LichtstandHealth"]),
    ],
    targets: [
        .target(name: "LichtstandKit"),
        // Aktionen für Assistent und eigene KI. Eigenes Modul: Seine Typen kennen Laborwerte, Zyklus, Blutzucker und Blutdruck nicht.
        .target(name: "LichtstandAktionen", dependencies: ["LichtstandKit"]),
        .target(name: "LichtstandUI", dependencies: ["LichtstandKit"]),
        .target(name: "LichtstandHealth", dependencies: ["LichtstandKit"]),
        .testTarget(name: "LichtstandKitTests", dependencies: ["LichtstandKit", "LichtstandAktionen"], exclude: ["Dateien"]),
    ],
    swiftLanguageModes: [.v5]
)
