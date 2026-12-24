import CryptoKit
import Foundation
import Security

/// Der gemeinsame Ort von App und Teilen-Ziel. Was dort liegt, ist verschlüsselt: Projektnamen und Beigelegtes stehen nie im Klartext auf der Platte.
/// Der Schlüssel liegt im Schlüsselbund, nur für dieses Gerät und nur, solange es entsperrt ist.
enum Sealed {
  static let group = "group.at.ittrail.werkbank"
  /// Ohne Gruppe (Bau ohne Signatur) der eigene Ordner: Die App läuft dann, nur das Teilen-Ziel findet nichts
  static var base: URL {
    let fm = FileManager.default
    let u = (fm.containerURL(forSecurityApplicationGroupIdentifier: group) ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]).appending(path: "geteilt", directoryHint: .isDirectory)
    try? fm.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
    var v = URLResourceValues(); v.isExcludedFromBackup = true; var m = u; try? m.setResourceValues(v)
    return u
  }
  static func write<T: Encodable>(_ value: T, to name: String) throws { try seal(JSONEncoder().encode(value)).write(to: base.appending(path: name), options: [.atomic, .completeFileProtection]) }
  static func read<T: Decodable>(_ type: T.Type, from name: String) -> T? { try? stored(type, in: name) }
  /// Wirft nur, solange es sich nicht lesen lässt, weil das Gerät gesperrt ist: Wer das für leer hielte, überschriebe es beim nächsten Sichern. Fehlt es oder ist es kaputt, kommt `nil`.
  static func stored<T: Decodable>(_ type: T.Type, in name: String) throws -> T? {
    let d: Data
    do { d = try Data(contentsOf: base.appending(path: name)) } catch let e as CocoaError where e.code == .fileReadNoPermission { throw e } catch { return nil }
    do { return try JSONDecoder().decode(type, from: open(d)) } catch let e as Keychain.Failure where e.locked { throw e } catch { return nil }
  }
  static func seal(_ d: Data) throws -> Data { try AES.GCM.seal(d, using: key()).combined! }
  static func open(_ d: Data) throws -> Data { try AES.GCM.open(.init(combined: d), using: key()) }

  /// Große Dateien in Stücken, denn dem Teilen-Ziel gibt iOS nur rund 120 MB. Jedes Stück kennt seine Stelle und ob es das letzte ist: Vertauschtes und Abgeschnittenes fällt auf.
  static func seal(_ from: URL, to: URL, chunk: Int = 1 << 20) throws {
    let k = try key(), input = try FileHandle(forReadingFrom: from); defer { try? input.close() }
    guard FileManager.default.createFile(atPath: to.path, contents: nil, attributes: [.protectionKey: FileProtectionType.complete]) else { throw CocoaError(.fileWriteUnknown) }
    let out = try FileHandle(forWritingTo: to); defer { try? out.close() }
    var n: UInt64 = 0, now = try input.read(upToCount: chunk) ?? Data()
    while true {
      let next = try input.read(upToCount: chunk) ?? Data()
      try autoreleasepool {
        let box = try AES.GCM.seal(now, using: k, authenticating: place(n, last: next.isEmpty)).combined!
        try out.write(contentsOf: withUnsafeBytes(of: UInt32(box.count).bigEndian) { Data($0) } + box)
      }
      if next.isEmpty { break }
      now = next; n += 1
    }
  }
  static func open(_ from: URL, to: URL) throws {
    let k = try key(), input = try FileHandle(forReadingFrom: from); defer { try? input.close() }
    guard FileManager.default.createFile(atPath: to.path, contents: nil, attributes: [.protectionKey: FileProtectionType.complete]) else { throw CocoaError(.fileWriteUnknown) }
    let out = try FileHandle(forWritingTo: to); defer { try? out.close() }
    let end = try input.seekToEnd(); try input.seek(toOffset: 0)
    var n: UInt64 = 0, at: UInt64 = 0
    while at < end {
      guard let h = try input.read(upToCount: 4), h.count == 4 else { throw CocoaError(.fileReadCorruptFile) }
      let size = Int(h.reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
      guard size <= 1 << 24, let box = try input.read(upToCount: size), box.count == size else { throw CocoaError(.fileReadCorruptFile) }
      at += UInt64(4 + size)
      try autoreleasepool { try out.write(contentsOf: AES.GCM.open(.init(combined: box), using: k, authenticating: place(n, last: at == end))) }
      n += 1
    }
    if n == 0 { throw CocoaError(.fileReadCorruptFile) }
  }
  private static func place(_ n: UInt64, last: Bool) -> Data { withUnsafeBytes(of: n.bigEndian) { Data($0) } + [last ? 1 : 0] }

  /// App-Gruppen gelten auch als Gruppen im Schlüsselbund; ohne Signatur gibt es beides nicht
  private static func key() throws -> SymmetricKey {
    let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
    return SymmetricKey(data: try Keychain.secret("teilen", accessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly, group: shared ? group : nil))
  }
}

/// Zufällige Schlüssel im Schlüsselbund. `ThisDeviceOnly`: Sie wandern in keine Sicherung und auf kein anderes Gerät.
enum Keychain {
  struct Failure: Error { let status: OSStatus; var locked: Bool { status == errSecInteractionNotAllowed } }
  static let service = "at.ittrail.werkbank"
  static func secret(_ name: String, accessible: CFString, group: String? = nil) throws -> Data {
    var find: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name, kSecReturnData: true, kSecUseDataProtectionKeychain: true]
    if let group { find[kSecAttrAccessGroup] = group }
    var out: CFTypeRef?
    let s = SecItemCopyMatching(find as CFDictionary, &out)
    if s == errSecSuccess, let d = out as? Data, d.count == 32 { return d }
    // Gesperrt ist nicht weg: Ein neuer Schlüssel würde alles Gespeicherte unlesbar machen
    guard s == errSecItemNotFound else { throw Failure(status: s) }
    var d = Data(count: 32)
    let r = d.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
    guard r == errSecSuccess else { throw Failure(status: r) }
    var add: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name, kSecValueData: d, kSecAttrAccessible: accessible, kSecUseDataProtectionKeychain: true]
    if let group { add[kSecAttrAccessGroup] = group }
    let a = SecItemAdd(add as CFDictionary, nil)
    if a == errSecDuplicateItem { return try secret(name, accessible: accessible, group: group) }
    guard a == errSecSuccess else { throw Failure(status: a) }
    return d
  }
  static func remove(_ name: String) { SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name, kSecUseDataProtectionKeychain: true] as [CFString: Any] as CFDictionary) }
}

/// Was das Teilen-Ziel von der App weiß und was es ihr hinterlässt
struct ShareTargets: Codable, Sendable {
  struct Place: Codable, Hashable, Sendable { let id: String, name: String, hue: Int, mark: String, pc: String }
  struct Agent: Codable, Hashable, Sendable { let id: String, project: String, title: String }
  var projects: [Place], agents: [Agent], locked: Bool, language: String?
  static let file = "ziele"
}
/// Der Ausgang: je Stück ein Zettel und der verschlüsselte Inhalt
struct Parcel: Codable, Identifiable, Sendable { let id: String, name: String, project: String, session: String?, at: Date; var tries: Int? }
enum Outbox {
  static var dir: URL { let u = Sealed.base.appending(path: "ausgang", directoryHint: .isDirectory); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete]); return u }
  static func put(_ file: URL, project: String, session: String?) throws {
    let p = Parcel(id: UUID().uuidString, name: file.lastPathComponent, project: project, session: session, at: .now), data = dir.appending(path: p.id + ".inhalt")
    // Der Zettel kommt zuletzt: Ohne ihn gilt ein Stück als nicht da
    do { try Sealed.seal(file, to: data); try Sealed.write(p, to: "ausgang/\(p.id).zettel") } catch { try? FileManager.default.removeItem(at: data); throw error }
  }
  static func list() -> [Parcel] {
    let all = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
    return all.filter { $0.hasSuffix(".zettel") }.compactMap { Sealed.read(Parcel.self, from: "ausgang/\($0)") }.sorted { $0.at < $1.at }
  }
  /// Legt den Inhalt offen in den eigenen Ordner der App
  static func open(_ p: Parcel) throws -> URL { let to = try Intake.place(p.name); try Sealed.open(dir.appending(path: p.id + ".inhalt"), to: to); return to }
  /// Merkt sich einen vergeblichen Versuch und liefert, der wievielte es war
  static func failed(_ p: Parcel) -> Int { var q = p; q.tries = (p.tries ?? 0) + 1; try? Sealed.write(q, to: "ausgang/\(p.id).zettel"); return q.tries! }
  static func drop(_ p: Parcel) { for e in ["zettel", "inhalt"] { try? FileManager.default.removeItem(at: dir.appending(path: "\(p.id).\(e)")) } }
}
/// Übergibt Geteiltes an den Ausgang. Was schon dort liegt, kommt bei einem zweiten Versuch nicht noch einmal dazu, und was sich nicht lesen ließ, wird genannt.
@MainActor struct Handover {
  enum Outcome: Equatable { case done, nothing, skipped([String]), noSpace }
  private(set) var given: Set<Int> = []
  mutating func run(_ items: [NSItemProvider], project: String, session: String?) async -> Outcome {
    var bad: [String] = []
    for (k, i) in items.enumerated() where !given.contains(k) {
      guard let u = await Intake.file(from: i) else { if Intake.kind(of: i) != nil { bad.append(i.suggestedName ?? t("app.file")) }; continue }
      defer { try? FileManager.default.removeItem(at: u.deletingLastPathComponent()) }
      do { try await Task.detached { try Outbox.put(u, project: project, session: session) }.value; given.insert(k) } catch { return .noSpace }
    }
    return !bad.isEmpty ? .skipped(bad) : given.isEmpty ? .nothing : .done
  }
}
