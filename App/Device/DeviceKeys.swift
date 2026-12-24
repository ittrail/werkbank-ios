import CryptoKit
import Foundation
import Security
import WerkbankKern

/// Der Ausweis dieses Geräts: ein P-256-Schlüssel in der Secure Enclave. Der private Teil verlässt sie nie, die App reicht nur zum Unterschreiben hinein.
/// Nur im Simulator, wo es keine Enclave gibt, liegt er im Schlüsselbund.
final class DeviceIdentity: Identity, @unchecked Sendable {
  private enum Key { case enclave(SecureEnclave.P256.Signing.PrivateKey), soft(P256.Signing.PrivateKey) }
  private let lock = NSLock()
  private var key: Key?
  private static let account = "ausweis"

  func publicKey() throws -> Data { switch try load() { case .enclave(let k): k.publicKey.derRepresentation; case .soft(let k): k.publicKey.derRepresentation } }
  func sign(data: Data) throws -> Data {
    do { return switch try load() { case .enclave(let k): try k.signature(for: data).derRepresentation; case .soft(let k): try k.signature(for: data).derRepresentation } }
    catch let e as KeyError { throw e }
    catch { throw KeyError.Other(reason: "sign") }
  }

  private func load() throws -> Key {
    try lock.withLock {
      if let key { return key }
      let find: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: Keychain.service, kSecAttrAccount: Self.account, kSecReturnData: true, kSecUseDataProtectionKeychain: true]
      var out: CFTypeRef?
      let s = SecItemCopyMatching(find as CFDictionary, &out)
      if s == errSecInteractionNotAllowed { throw KeyError.Locked }
      if s == errSecSuccess, let d = out as? Data {
        // Bei der Enclave liegt hier nur ein verpackter Verweis, mit dem kein anderes Gerät etwas anfangen kann
        do { let k: Key = SecureEnclave.isAvailable ? .enclave(try .init(dataRepresentation: d)) : .soft(try .init(rawRepresentation: d)); key = k; return k } catch { throw KeyError.Lost }
      }
      guard s == errSecItemNotFound else { throw KeyError.Other(reason: "keychain \(s)") }
      let k: Key, data: Data
      if SecureEnclave.isAvailable {
        var e: Unmanaged<CFError>?
        // Ab dem ersten Entsperren nach dem Einschalten: Sonst könnte die App im Hintergrund nicht nachsehen
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, .privateKeyUsage, &e) else { throw KeyError.Other(reason: "access") }
        do { let x = try SecureEnclave.P256.Signing.PrivateKey(accessControl: access); k = .enclave(x); data = x.dataRepresentation } catch { throw KeyError.Other(reason: "enclave") }
      } else { let x = P256.Signing.PrivateKey(); k = .soft(x); data = x.rawRepresentation }
      let add: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: Keychain.service, kSecAttrAccount: Self.account, kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, kSecUseDataProtectionKeychain: true]
      let a = SecItemAdd(add as CFDictionary, nil)
      guard a == errSecSuccess else { throw a == errSecInteractionNotAllowed ? KeyError.Locked : .Other(reason: "keychain \(a)") }
      key = k; return k
    }
  }
}

/// Schlüssel für den Zwischenspeicher des Kerns
final class DeviceVault: Vault, Sendable {
  func cacheKey() throws -> Data {
    do { return try Keychain.secret("speicher", accessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly) }
    catch let e as Keychain.Failure { throw e.locked ? KeyError.Locked : .Other(reason: "keychain \(e.status)") }
  }
}
