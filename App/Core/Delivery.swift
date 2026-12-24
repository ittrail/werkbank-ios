import CryptoKit
import Foundation
import WerkbankKern

/// Bringt hinüber, was das Teilen-Ziel hinterlassen hat, sobald der PC des Projekts da ist
@MainActor final class Delivery {
  private var busy = false
  /// Was das Teilen-Ziel zur Auswahl zeigt. Geschrieben wird beim Verlassen der App, denn vorher sieht es niemand.
  static func publish(_ store: Store, locked: Bool, language: String?) {
    guard !store.demo else { return }
    let mine = store.visible.filter { $0.level == .work }, ids = Set(mine.map(\.id))
    let places = mine.prefix(200).map { ShareTargets.Place(id: $0.id, name: $0.name, hue: Int($0.hue), mark: $0.mark, pc: store.peer($0.peer)?.name ?? "") }
    let agents = (store.board.needs + store.board.working + store.board.rest).filter { ids.contains($0.projectId) && $0.state != .readyElsewhere }.prefix(40).map { ShareTargets.Agent(id: $0.id, project: $0.projectId, title: $0.title) }
    let all = ShareTargets(projects: Array(places), agents: Array(agents), locked: locked, language: language)
    Task.detached(priority: .utility) { try? Sealed.write(all, to: ShareTargets.file) }
  }
  /// Was gerade nicht durchging, ruht eine Weile. Nachgesehen wird bei jeder Änderung an den Leitungen, sonst wären alle Versuche in Sekunden verbraucht.
  private var rests: [String: Date] = [:]
  static let pause: TimeInterval = 300, most = 5
  typealias Upload = @MainActor (_ p: Parcel, _ file: URL) async throws -> String

  func run(_ store: Store, now: Date = .now, upload: Upload? = nil) async {
    guard !busy, !store.demo else { return }
    busy = true; defer { busy = false }
    var n = 0
    for p in await Task.detached(operation: { Outbox.list() }).value where rests[p.id].map({ $0 <= now }) ?? true {
      guard store.project(p.project) != nil else {
        // Nur wegwerfen, wenn sicher ist, dass es das Projekt nicht mehr gibt
        if !store.peers.contains(where: { $0.status != .connected }) { Outbox.drop(p); store.tell(t("app.shareNoTarget", ["name": p.name]), error: true) }
        continue
      }
      guard store.rights(p.project).work else { continue }
      do {
        let file = try await Task.detached { try Outbox.open(p) }.value
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let path = if let upload { try await upload(p, file) } else { try await store.client.upload(project: p.project, name: p.name, path: file.path, progress: nil) }
        if let s = p.session { store.drafts[s] = (store.drafts[s] ?? "") + "\"\(path)\" " }
        Outbox.drop(p); n += 1
      } catch {
        // Ein Stück, das nicht durchgeht, hält die anderen nicht auf. Reißt nur die Leitung, bleibt es liegen und geht gleich mit der nächsten hinaus.
        if Self.line(error) || !store.rights(p.project).work { store.fail(error); continue }
        // Verbraucht wird ein Versuch nur, wenn der PC selbst nein sagt. Ist dieses Gerät gesperrt oder voll, liegt es nicht an der Datei.
        if Self.broken(error) || error is Fail && Outbox.failed(p) >= Self.most { Outbox.drop(p); store.tell(t("ios.shareFailed", ["name": p.name]), error: true); continue }
        rests[p.id] = now.addingTimeInterval(Self.pause); store.tell("\(p.name): \(sentence(error))", error: true)
      }
    }
    if n > 0 { store.tell(t("app.shareArrived", ["n": n])) }
  }
  private static func line(_ e: any Error) -> Bool { if case Fail.Failed(let p) = e { ["errOffline", "errLost", "errSlow", "errBusy", "errProxyDown", "errProxyBusy"].contains { p.key == "remote.\($0)" } } else { false } }
  /// Fehlt der Inhalt oder ist er beschädigt, hilft auch Warten nicht
  private static func broken(_ e: any Error) -> Bool { e is CryptoKitError || [.fileReadCorruptFile, .fileReadNoSuchFile, .fileNoSuchFile].contains((e as? CocoaError)?.code) }
}
