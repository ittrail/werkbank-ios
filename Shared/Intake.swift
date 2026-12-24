import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Macht aus Fotos und Dateien etwas, das am PC ankommt und das Claude lesen kann
enum Intake {
  /// Eigener Ordner je Datei: So behält sie ihren Namen und lässt sich spurlos entfernen
  static func place(_ name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: "ablage/\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
    return dir.appending(path: name)
  }
  static func copy(_ url: URL) throws -> URL {
    let own = url.startAccessingSecurityScopedResource(); defer { if own { url.stopAccessingSecurityScopedResource() } }
    if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .heic) || type.conforms(to: .heif) { return try image(url, name: url.deletingPathExtension().lastPathComponent) }
    let to = try place(url.lastPathComponent); try FileManager.default.copyItem(at: url, to: to); return to
  }
  /// Claude liest kein HEIC. Fotos kommen als JPEG an, höchstens 3000 Punkte lang; das reicht auch für Kleingedrucktes.
  static func image(_ url: URL, name: String) throws -> URL { try image(CGImageSourceCreateWithURL(url as CFURL, nil), name) }
  static func image(_ data: Data, name: String) throws -> URL { try image(CGImageSourceCreateWithData(data as CFData, nil), name) }
  private static func image(_ src: CGImageSource?, _ name: String) throws -> URL {
    let to = try place(name + ".jpg")
    guard let src,
          let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3000] as CFDictionary),
          let dst = CGImageDestinationCreateWithURL(to as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw CocoaError(.fileReadCorruptFile) }
    // Ohne die Angaben der Kamera: Der Ort einer Aufnahme geht niemanden etwas an
    CGImageDestinationAddImage(dst, img, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
    guard CGImageDestinationFinalize(dst) else { throw CocoaError(.fileWriteUnknown) }
    return to
  }
  /// Als was sich Beigelegtes holen lässt; `nil`, wenn es gar keine Datei ist
  static func kind(of p: NSItemProvider) -> UTType? { p.registeredContentTypes.first { $0.conforms(to: .image) } ?? p.registeredContentTypes.first { $0.conforms(to: .data) } }
  @MainActor static func file(from p: NSItemProvider) async -> URL? {
    guard let type = kind(of: p) else { return nil }
    let name = p.suggestedName ?? t("app.photoName")
    return await withCheckedContinuation { c in
      _ = p.loadFileRepresentation(for: type, openInPlace: false) { url, _, _ in
        guard let url else { c.resume(returning: nil); return }
        if type.conforms(to: .image), !type.conforms(to: .png), !type.conforms(to: .gif), let u = try? image(url, name: (name as NSString).deletingPathExtension) { c.resume(returning: u); return }
        c.resume(returning: try? copy(url))
      }
    }
  }
}
