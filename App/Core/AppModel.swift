import SwiftUI
import UIKit
import WerkbankKern

/// Hält zusammen, was es je App nur einmal gibt: den Stand (echt oder als Beispiel), den Weg, die Einstellungen und die Sperre
@MainActor @Observable final class AppModel {
  static let shared = AppModel()
  private(set) var store: Store?
  let settings: Settings, network: NetworkState, lock: AppLock, pending = PendingLink()
  @ObservationIgnored private(set) lazy var background = Background(settings, store: { [weak self] in self?.store }, opened: { [weak self] in await self?.opened() })
  @ObservationIgnored private let delivery = Delivery()
  private(set) var nav = Nav()
  /// Warum es keinen Stand gibt, etwa weil der Schlüsselspeicher noch gesperrt ist
  private(set) var trouble: String?

  @ObservationIgnored private let launch = Launch()
  /// Zwei Kerne zugleich am selben Ordner darf es nicht geben: Erst wenn der alte zu ist, kommt der neue
  @ObservationIgnored private var closing: Task<Void, Never>?
  @ObservationIgnored private var opening: Task<Void, Never>?
  @ObservationIgnored private var arrived = false
  /// Sobald die Größe des Fensters feststeht
  func arrive() { if !arrived, launch.scene != nil, let store { launch.go(store, nav) }; arrived = true }

  private init() {
    settings = Settings(); network = NetworkState(settings); lock = AppLock(settings)
    if let l = launch.lang { settings.language = l }
    if let s = launch.scene { openDemo(s) } else { openReal() }
    network.onChange = { [weak self] in self?.store?.client.networkChanged() }
  }
  private func ready() {
    store?.onPeers = { [weak self] in self?.deliver() }
    store?.onNeeds = { [weak self] new in
      guard let self else { return }
      if UIApplication.shared.applicationState == .active { UINotificationFeedbackGenerator().notificationOccurred(.warning) } else { Task { await self.background.tell(new, badge: self.store?.needs.count ?? 0) } }
    }
  }

  private func deliver() { if let store { Task { await delivery.run(store) } } }

  /// Vordergrund, Umschalter, Hintergrund
  func move(from old: ScenePhase, to new: ScenePhase) {
    switch new {
    case .active: store?.recall(); lock.enter(store); if store == nil, trouble != nil { openReal() }; background.enter(); deliver()
    // Auch die eigene Frage nach dem Gesicht macht die App kurz inaktiv. Das ist kein Verlassen, sonst wäre sie nach dem Entsperren gleich wieder zu.
    case .inactive: if old == .active, !lock.asking { lock.leave(store) }
    case .background: lock.leave(store); background.leave(); if let store { store.keep(); Delivery.publish(store, locked: lock.active(store), language: settings.language) }
    @unknown default: break
    }
  }
  /// `werkbank://koppeln/…`: Der Link enthält ein Geheimnis und steht darum in keinem Protokoll
  func open(_ u: URL) {
    guard u.scheme == "werkbank", u.host() == "koppeln" || u.path.contains("koppeln") else { return }
    let link = u.absoluteString
    Task {
      if store?.demo == true, launch.scene == nil { leaveDemo() }
      _ = await opened()
      lock.whenOpen { [self] in pending.link = link; nav.sheet = .pair }
    }
  }
  /// Der Kern liest beim Öffnen von der Platte, darum abseits des Hauptfadens. Bis er steht, zeigt die App nur die leere Tafel.
  func openReal() {
    guard opening == nil else { return }
    let after = closing, name = UIDevice.current.name, ear = Ear()
    trouble = nil
    opening = Task {
      await after?.value
      do {
        let client = try await Task.detached(priority: .userInitiated) {
          let dirs = try Folders.app()
          return try Client(options: Options(dataDir: dirs.data, cacheDir: dirs.cache, deviceName: name, version: Folders.version), identity: DeviceIdentity(), vault: DeviceVault(), watcher: ear)
        }.value
        store = Store(demo: false, client: client, ear: ear); ready(); lock.start(store); background.resume()
      } catch { trouble = sentence(error) }
      opening = nil
    }
  }
  /// Im Hintergrund geweckt, muss der Stand erst da sein
  func opened() async -> Store? { await opening?.value; return store }
  func openDemo(_ scene: String) {
    if let s = store?.stop() { closing = s }; nav = Nav()
    let lang = Texts.current.lang.rawValue
    let ear = Ear()
    store = Store(demo: true, client: .demo(lang: lang, scene: scene, cacheDir: (try? Folders.app().cache) ?? NSTemporaryDirectory(), watcher: ear), ear: ear)
    ready()
  }
  func leaveDemo() { _ = store?.stop(); store = nil; nav = Nav(); openReal() }
  /// Erster Start: Auch das leere Beispiel zeigt ihn, damit er sich prüfen lässt
  var firstStart: Bool { store.map { $0.peers.isEmpty && (!$0.demo || launch.scene == "leer") } ?? false }

  nonisolated enum Folders {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    /// Stand und Kopien liegen getrennt: Den Zwischenspeicher darf das System leeren. Nichts davon wandert in eine Sicherung.
    static func app() throws -> (data: String, cache: String) {
      let fm = FileManager.default
      var data = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appending(path: "werkbank", directoryHint: .isDirectory)
      try fm.createDirectory(at: data, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
      var v = URLResourceValues(); v.isExcludedFromBackup = true; try data.setResourceValues(v)
      return (data.path, try fm.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true).path)
    }
  }
}
