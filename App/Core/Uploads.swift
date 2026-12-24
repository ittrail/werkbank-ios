import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import WerkbankKern

/// Bringt Fotos und Dateien auf den PC. Danach steht ihr Pfad dort in der Eingabe.
@MainActor @Observable final class UploadModel {
  struct Item: Identifiable { let id = UUID(); let name: String; var sent = 0.0; let stop: Stop }
  private(set) var items: [Item] = []

  final class Stop: UploadProgress, @unchecked Sendable {
    private let lock = NSLock(); private var off = false
    var tell: (@Sendable (Double) -> Void)?
    func cancel() { lock.withLock { off = true } }
    func progress(sent: UInt64, total: UInt64) -> Bool { tell?(total == 0 ? 1 : Double(sent) / Double(total)); return lock.withLock { !off } }
  }
  func cancel(_ id: UUID) { items.first { $0.id == id }?.stop.cancel() }

  func take(_ providers: [NSItemProvider], project: String, store: Store, done: @escaping (String) -> Void) async {
    for p in providers { if let u = await Intake.file(from: p) { await send(u, project: project, store: store, done: done) } else { Self.unreadable(p.suggestedName, store) } }
  }
  private static func unreadable(_ name: String?, _ store: Store) { store.tell(name.map { t("ios.unreadable", ["name": $0]) } ?? t("app.uploadUnreadable"), error: true) }
  /// Gewählte Dateien und Fotos in den eigenen Ordner holen. Was sich nicht lesen lässt, wird genannt und nicht still ausgelassen.
  static func own(_ files: [URL], _ store: Store) -> [URL] { files.compactMap { u in do { return try Intake.copy(u) } catch { unreadable(u.lastPathComponent, store); return nil } } }
  static func own(_ picks: [PhotosPickerItem], _ store: Store) async -> [URL] {
    var urls: [URL] = []
    for (i, p) in picks.enumerated() {
      let name = "\(t("app.photoName")) \(Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.omitted))) \(i + 1)"
      do {
        if p.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
          guard let c = try await p.loadTransferable(type: Clip.self) else { throw CocoaError(.fileReadUnknown) }
          let to = c.url.deletingLastPathComponent().appending(path: "\(name).\(c.url.pathExtension.nonEmpty ?? "mov")"); try FileManager.default.moveItem(at: c.url, to: to); urls.append(to)
        } else {
          guard let d = try await p.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadUnknown) }
          urls.append(try Intake.image(d, name: name))
        }
      } catch { unreadable(nil, store) }
    }
    return urls
  }
  /// Lädt eine Datei hoch, die schon in unserem eigenen Ordner liegt, und räumt sie danach weg
  func send(_ url: URL, project: String, store: Store, done: @escaping (String) -> Void) async {
    let stop = Stop(), item = Item(name: url.lastPathComponent, stop: stop)
    stop.tell = { [weak self] f in Task { @MainActor in if let k = self?.items.firstIndex(where: { $0.id == item.id }) { self?.items[k].sent = f } } }
    items.append(item)
    defer { items.removeAll { $0.id == item.id }; try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    do { done("\"\(try await store.client.upload(project: project, name: url.lastPathComponent, path: url.path, progress: stop))\" ") } catch { store.fail(error) }
  }
}

/// Ein Video, wie Fotos es herausgibt: als Datei. Im Speicher wäre es schnell größer als alles, was iOS einer App lässt.
struct Clip: Transferable {
  let url: URL
  static var transferRepresentation: some TransferRepresentation { FileRepresentation(importedContentType: .movie) { Clip(url: try Intake.copy($0.file)) } }
}

/// Was gerade hochgeladen wird, mit Abbrechen
struct UploadStrip: View {
  let model: UploadModel
  var body: some View {
    ForEach(model.items) { i in
      HStack(spacing: 10) {
        Text(i.name).font(.footnote).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220, alignment: .leading)
        ProgressView(value: i.sent).tint(.gruen)
        IconButton(.close, t("app.uploadCancel", ["name": i.name]), size: 14) { model.cancel(i.id) }
      }
      .padding(.leading, 16).foregroundStyle(Color.ink).background(Color.tisch2)
    }
  }
}
