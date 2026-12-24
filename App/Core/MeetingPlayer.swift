import AVFoundation
import SwiftUI
import WerkbankKern

/// Der Takt einer Aufnahme. Er zählt nur Zeit, in der wirklich etwas lief: Puffert eine Spur, steht er, und war die App weg, holt er das nicht nach.
struct Beat {
  private(set) var at = 0.0
  private var last = ContinuousClock.now
  /// So weit dürfen zwei Schritte auseinanderliegen. Mehr heißt, dass die App angehalten war.
  static let gap = Duration.seconds(1)
  mutating func set(_ t: Double, now: ContinuousClock.Instant = .now) { at = t; last = now }
  mutating func go(waits: Bool, now: ContinuousClock.Instant = .now) { let d = last.duration(to: now); last = now; if !waits, d < Self.gap { at += d / .seconds(1) } }
}

/// Alle Spuren einer Aufnahme auf einer Zeitachse. Die Uhr gibt den Takt, nicht eine der Spuren: So laufen Ton und Bild auch dann zusammen, wenn eine später beginnt.
@MainActor @Observable final class MeetingPlayer {
  private(set) var at = 0.0
  private(set) var playing = false
  private(set) var video: AVPlayer?
  let end: Double, meeting: Meeting
  var area = 0 { didSet { if area != oldValue { openVideo(); seek(at) } } }
  private struct Track {
    let player: AVPlayer, offset: Double, length: Double
    /// Die Stelle in dieser Spur; `nil`, wenn sie noch nicht begonnen hat oder schon zu Ende ist
    @MainActor func local(_ at: Double) -> Double? {
      let l = at - offset, d = player.currentItem?.duration
      return l < 0 || l > length || (d.map { $0.isNumeric && l >= $0.seconds } ?? false) ? nil : l
    }
    /// Will spielen und wartet noch auf Daten vom PC. Eine, die gar nicht zu laden ist, hält die anderen nicht auf.
    @MainActor var waits: Bool { player.timeControlStatus == .waitingToPlayAtSpecifiedRate && player.reasonForWaitingToPlay != .noItemToPlay && player.currentItem?.status != .failed }
  }
  @ObservationIgnored private var tracks: [Track] = []
  @ObservationIgnored private var beat = Beat()
  private final class Ears { var all: [any NSObjectProtocol] = []; deinit { all.forEach(NotificationCenter.default.removeObserver) } }
  @ObservationIgnored private let ears = Ears()
  @ObservationIgnored private var tick: Task<Void, Never>?
  @ObservationIgnored private let source: (String) -> URL?
  @ObservationIgnored private var from: URL?

  init(_ m: Meeting, source: @escaping (String) -> URL?) {
    meeting = m; self.source = source
    end = max(m.durationS, m.videos.map(\.stopS).max() ?? 0, m.shots.map(\.atS).max() ?? 0, 1)
    openVideo()
    // Ein Anruf hält an, und ohne die Kopfhörer, die eben noch drin waren, soll die Besprechung nicht aus dem Lautsprecher weitergehen
    ears.all = [AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification].map { name in
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
        let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).map { $0 == AVAudioSession.InterruptionType.began.rawValue } ?? false
        let pulled = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        if began || pulled { MainActor.assumeIsolated { self?.pause() } }
      }
    }
  }
  private var probe: URL? { (meeting.audio.first?.file ?? meeting.videos.first?.file).flatMap(source) }
  /// Nach einer Pause können die Adressen im Kern neue sein, die alten antworten dann nicht mehr
  func refresh() { if from != probe { openVideo(); seek(at) } }
  private func openVideo() {
    from = probe
    for t in tracks { t.player.pause() }
    tracks = meeting.audio.compactMap { a in source(a.file).map { Track(player: AVPlayer(url: $0), offset: a.offsetS, length: .infinity) } }
    video = nil
    if let v = meeting.videos[safe: area], let u = source(v.file) { let p = AVPlayer(url: u); p.isMuted = true; video = p; tracks.append(Track(player: p, offset: v.startS, length: v.stopS - v.startS)) }
  }
  func toggle() { playing ? pause() : play() }
  func play() {
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio); try? AVAudioSession.sharedInstance().setActive(true)
    playing = true; seek(at >= end ? 0 : at)
    tick?.cancel()
    tick = Task { [weak self] in while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)); self?.step() } }
  }
  func pause() { playing = false; tick?.cancel(); for t in tracks { t.player.pause() } }
  func seek(_ to: Double) {
    at = min(end, max(0, to)); beat.set(at)
    for t in tracks { if let local = t.local(at) { t.player.seek(to: CMTime(seconds: local, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero); if playing { t.player.play() } } else { t.player.pause() } }
  }
  private func step() {
    guard playing else { return }
    // Puffert eine Spur, warten alle. Sonst liefe die eine der anderen davon und müsste danach zurückspringen.
    let waits = tracks.contains { $0.waits && $0.local(at) != nil }
    beat.go(waits: waits); let now = beat.at
    if waits { for t in tracks where t.player.timeControlStatus == .playing { t.player.pause() }; return }
    if now >= end { at = end; pause(); return }
    at = now
    for t in tracks {
      guard let local = t.local(now) else { t.player.pause(); continue }
      if t.player.timeControlStatus == .paused { t.player.playImmediately(atRate: 1) }
      if t.player.timeControlStatus == .playing, abs(t.player.currentTime().seconds - local) > 0.3 { t.player.seek(to: CMTime(seconds: local, preferredTimescale: 600)) }
    }
  }
}
