// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "WerkbankTerminal",
  defaultLocalization: "de",
  // macOS nur, damit die Prüfungen des Kerns ohne Simulator laufen; die Ansicht gibt es dort nicht
  platforms: [.iOS(.v18), .macOS(.v15)],
  products: [.library(name: "WerkbankTerminal", targets: ["WerkbankTerminal"])],
  targets: [
    .target(name: "TerminalKern"),
    .target(name: "WerkbankTerminal", dependencies: ["TerminalKern"], resources: [.copy("Schrift"), .copy("Texte"), .copy("Lizenzen")]),
    .testTarget(name: "TerminalKernTests", dependencies: ["TerminalKern"], resources: [.copy("Vorlagen")]),
  ]
)
