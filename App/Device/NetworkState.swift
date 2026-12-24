import Network
import SwiftUI
import WerkbankKern

/// Netz und Strom. Sagt dem Kern sofort Bescheid, wenn das Netz wechselt, statt auf den Abriss zu warten.
@MainActor @Observable final class NetworkState {
  private(set) var online = true
  private(set) var metered = false
  private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
  /// Vorschaubilder und Videos zurückhalten
  var sparing: Bool { metered && settings.saveData }
  @ObservationIgnored var onChange: (() -> Void)?
  @ObservationIgnored private let monitor = NWPathMonitor()
  @ObservationIgnored private let settings: Settings
  @ObservationIgnored private var last: String?
  init(_ s: Settings) {
    settings = s
    monitor.pathUpdateHandler = { [weak self] p in
      let sign = p.status == .satisfied ? p.availableInterfaces.map(\.name).joined(separator: ",") + "\(p.supportsIPv4)\(p.supportsIPv6)" : "aus", on = p.status == .satisfied, cost = p.isExpensive || p.isConstrained
      Task { @MainActor in self?.take(sign, on, cost) }
    }
    monitor.start(queue: .global(qos: .utility))
    NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled } }
  }
  private func take(_ sign: String, _ on: Bool, _ cost: Bool) {
    if online != on { online = on }
    if metered != cost { metered = cost }
    if let last, last != sign { onChange?() }
    last = sign
  }
}
