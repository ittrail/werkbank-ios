import SwiftUI
import WerkbankKern
@preconcurrency import AVFoundation

/// Der allererste Bildschirm: ein Satz, was die App tut, der Knopf, und wo es den Code gibt
struct WelcomeScreen: View {
  @Environment(AppModel.self) private var app
  @Environment(Nav.self) private var nav
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 16) { ForEach(Array([(7, "SL"), (0, "PK"), (3, "FP")].enumerated()), id: \.offset) { _, x in Mark(hue: x.0, mark: x.1, size: 58, hung: true) } }
          .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 34).background { Pegboard().padding(.top, -400) }.accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 14) {
          Text("Werkbank").font(.engraved(36, .largeTitle)).accessibilityAddTraits(.isHeader)
          Text(t("app.welcome")).font(.title3).fixedSize(horizontal: false, vertical: true)
          Button { nav.sheet = .pair } label: { IconLabel(t("app.connect"), .scan) }.buttonStyle(.plate(.main, wide: true)).padding(.top, 10)
          VStack(alignment: .leading, spacing: 6) {
            Text(t("app.whereCode")).font(.body.weight(.semibold))
            Text(t("app.whereCodePc")).fixedSize(horizontal: false, vertical: true)
            Text(t("app.whereCodeService")).fixedSize(horizontal: false, vertical: true)
          }
          .foregroundStyle(Color.ink2).padding(.top, 10)
          Button(t("app.lookAround")) { app.openDemo("voll") }.buttonStyle(.plate(wide: true)).padding(.top, 14)
          Text(t("app.lookAroundText")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
          // Die Einstellungen gibt es erst mit einem PC, diese beiden braucht man vielleicht vorher
          FlowRow(spacing: 24) { ForEach(Support.allCases, id: \.self) { s in SupportLink(to: s) { Text(s.title).font(.subheadline).underline().frame(minHeight: 44).contentShape(.rect) } } }.foregroundStyle(Color.ink2).padding(.top, 6)
        }
        .padding(24).frame(maxWidth: 520, alignment: .leading)
      }
    }
    .foregroundStyle(Color.ink).background { Color.tisch.ignoresSafeArea() }
  }
}

/// Verbinden: scannen, Ziffern vergleichen, fertig
struct PairSheet: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var phase
  @State private var access = AVCaptureDevice.authorizationStatus(for: .video)
  @State private var camera = AVCaptureDevice.default(for: .video) != nil
  @State private var link = ""
  @State private var problem: String?
  /// Der Proxy will erst einen Zugangscode sehen, etwa weil er sich seit der Einladung geändert hat
  @State private var locked: (link: String, host: String)?
  /// Ein guter Link, der nur gerade nicht durchkam. Lebt nicht länger als dieses Blatt.
  @State private var again: String?
  @State private var tried: String?
  @State private var joining = false
  @State private var began = false
  @State private var dialing: Task<Void, Never>?
  @State private var typing = false
  @Environment(\.low) private var low
  /// Liegt hier und nicht bei der Kamera: Die geht nach jedem Fehlschlag neu auf und läse denselben Code sofort wieder
  @State private var sight = Sight()
  @FocusState private var focused: Bool

  var body: some View {
    Group {
      if let p = store.pairing { step(p) } else if joining { connecting(nil) } else if let l = locked { askCode(l.link, l.host) } else { scan }
    }
    .foregroundStyle(Color.ink).frame(maxWidth: .infinity, maxHeight: .infinity).background { Color.tisch.ignoresSafeArea() }
    .interactiveDismissDisabled(store.pairing != nil)
    .sensoryFeedback(.success, trigger: store.pairing?.step == .waitingForOther) { $1 }
    .onChange(of: store.pairing == nil) { _, none in
      // Drüben bestätigt: Die Marken hängen schon an der Lochwand, mehr braucht es nicht
      if none, began, !joining { dismiss() }
    }
    .onChange(of: phase) { access = AVCaptureDevice.authorizationStatus(for: .video) }
    // Auch ein Link, der kommt, während dieses Blatt schon offen ist, gilt: Er ersetzt, was gerade läuft
    .onChange(of: pending.link, initial: true) { _, l in
      guard let l else { return }
      pending.link = nil
      if joining || store.pairing != nil { dialing?.cancel(); store.client.cancelPairing(); joining = false }
      go(l)
    }
  }
  @Environment(PendingLink.self) private var pending

  private var scan: some View {
    let live = camera && access != .denied && access != .restricted
    return VStack(spacing: 0) {
      if low { LowBar(t("app.connect")) }
      else { HStack { Heading(t("app.connect")); Spacer(); IconButton(.close, t("common.close")) { dismiss() }.keyboardShortcut(.cancelAction) }.bar().padding(.leading, 20).padding(.trailing, 8).padding(.top, 10) }
      if live, !typing {
        ZStack {
          Color.black
          if access == .authorized { ScannerView { if sight.reads($0), let s = $0 { go(s) } } }
          Viewfinder().stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .square)).frame(width: 236, height: 236).accessibilityHidden(true)
        }
        .overlay(alignment: .bottom) { if problem != nil || again != nil { VStack(alignment: .leading, spacing: 10) { if let problem { Note(problem) }; retry }.padding(12) } }
        .task { if access == .notDetermined { access = await AVCaptureDevice.requestAccess(for: .video) ? .authorized : .denied } }
        .accessibilityElement(children: .contain).accessibilityLabel(t("app.scanLabel"))
        VStack(alignment: .leading, spacing: 14) {
          Text(t("app.scanHow")).fixedSize(horizontal: false, vertical: true)
          Button { typing = true; focused = true } label: { IconLabel(t("remote.paste"), .links) }.buttonStyle(.plate(wide: true))
        }
        .padding(20)
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 14) {
            if !live, camera { Note(t("app.cameraDenied"), .camera); Button(t("app.openSettings")) { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }.buttonStyle(.plate) }
            Text(t("app.pasteHow")).fixedSize(horizontal: false, vertical: true)
            ZStack(alignment: .topLeading) {
              // Das eigene Muster eines Feldes bricht nicht um und verlöre in großer Schrift sein Ende
              if link.isEmpty { Text(verbatim: "werkbank://koppeln/…").foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true).allowsHitTesting(false).accessibilityHidden(true) }
              TextField(text: $link, prompt: Text(verbatim: ""), axis: .vertical) { Text(t("remote.linkField")) }.lineLimit(2...5).focused($focused).autocorrectionDisabled().textInputAutocapitalization(.never).privacySensitive().accessibilityLabel(t("remote.linkField"))
            }
            .font(.mono(14, .body)).field(focused: focused)
            PasteButton(payloadType: String.self) { s in Task { @MainActor in link = s.first ?? ""; if !link.isEmpty { go(link) } } }.buttonBorderShape(.roundedRectangle(radius: 7)).tint(.gruen)
            if let problem { Note(problem) }
            retry
            Button(t("remote.joinGo")) { go(link) }.buttonStyle(.plate(.main, wide: true)).disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if live { Button { typing = false; problem = nil } label: { IconLabel(t("app.backToCamera"), .camera) }.buttonStyle(.plate(wide: true)) }
          }
          .padding(20).frame(maxWidth: 520)
        }
        .aboveKeys()
      }
    }
  }
  /// Ohne diesen Knopf müsste man den Link noch einmal suchen, und derselbe Code zählt erst wieder, wenn die Kamera kurz woanders war
  @ViewBuilder private var retry: some View { if let l = again { Button(t("session.retry")) { go(l) }.buttonStyle(.plate(wide: true)) } }
  private func go(_ s: String) {
    guard !joining else { return }
    again = nil
    let info: LinkInfo
    do { info = try store.client.checkLink(link: s) } catch { problem = sentence(error); AccessibilityNotification.Announcement(problem ?? "").post(); return }
    problem = nil; locked = nil; joining = true; began = true; focused = false; tried = s
    dialing = Task {
      do { try await store.client.join(link: s) } catch {
        if !Task.isCancelled {
          problem = sentence(error); began = false; typing = !camera || access != .authorized
          if case Fail.Failed(let p)? = error as? Fail, ["remote.relayCodeNeeded", "remote.relayCodeWrong", "remote.relayCodeExpired"].contains(p.key) {
            locked = (s, info.proxyHost)
            // Dass er einen verlangt, sagt die Seite selbst. Zu melden ist nur ein falscher.
            if p.key == "remote.relayCodeNeeded" { problem = nil }
          }
          if case Fail.Failed(let p)? = error as? Fail, ["remote.errInviterAway", "remote.errProxyDown", "remote.errProxyBusy", "remote.errPairLost"].contains(p.key) { again = s }
        }
      }
      if !Task.isCancelled { joining = false; link = "" }
    }
  }
  /// Hinter ~ steht der Zugangscode aus der Einladung. Er ginge dem eingetippten vor, und gerade der hat nicht gestimmt.
  private func plain(_ link: String) -> String {
    guard let h = link.firstIndex(of: "#"), let t = link[h...].firstIndex(of: "~") else { return link }
    return String(link[..<t])
  }
  private func askCode(_ link: String, _ host: String) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack { Heading(t("app.enterCode")); Spacer(); IconButton(.close, t("common.close")) { locked = nil; problem = nil } }.bar()
        if let problem { Note(problem, .lock) }
        Text(t("app.enterCodeText", ["host": host])).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
        CodeField(now: true) { try store.client.setProxyCode(proxy: host, code: $0); go(plain(link)) }
      }
      .padding(20).frame(maxWidth: 520, alignment: .leading).frame(maxWidth: .infinity)
    }
    .aboveKeys()
  }
  @ViewBuilder private func step(_ p: Pairing) -> some View {
    switch p.step {
    case .connecting: connecting(nil)
    case .compare: Digits(pairing: p) { store.client.confirm(same: $0); if !$0 { began = false; dismiss() } }
    case .waitingForOther: connecting(p)
    }
  }
  private func connecting(_ p: Pairing?) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          LinkMark(state: .dial, size: 26).alignmentGuide(.firstTextBaseline) { $0[.bottom] - $0.height * 0.2 }
          Heading(p.map { t("remote.codeWaiting", ["name": $0.peerName]) } ?? t("remote.joinBusy"))
        }
        Text(t(p == nil ? "remote.joinDialing" : "remote.codeSaid")).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
        Button(t("common.cancel")) { dialing?.cancel(); store.client.cancelPairing(); joining = false; began = false; again = tried }.buttonStyle(.plate).padding(.top, 8)
      }
      .padding(24).frame(maxWidth: 480, alignment: .topLeading).padding(.top, 40).frame(maxWidth: .infinity)
    }
  }
}

/// Link, der die App geöffnet hat. Enthält ein Geheimnis: Er wird einmal gelesen und dann vergessen.
@MainActor @Observable final class PendingLink { var link: String? }

/// Das gelbe Schild mit sechs Ziffern in zwei Gruppen
private struct Digits: View {
  let pairing: Pairing
  let answer: (Bool) -> Void
  var body: some View {
    let a = pairing.code.prefix(3), b = pairing.code.dropFirst(3)
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Heading(t("remote.codeAsk", ["name": pairing.peerName]), 24)
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 26) { Text(a); Text(b) }
          VStack(alignment: .leading, spacing: 4) { Text(a); Text(b) }
        }
        .font(.engraved(76, .largeTitle)).lineLimit(1).tracking(3).accessibilityElement(children: .ignore).accessibilityLabel(t("remote.codeRead", ["code": pairing.code.map(String.init).joined(separator: " ")]))
        Text(t("remote.codeWhy", ["name": pairing.peerName])).fixedSize(horizontal: false, vertical: true)
        VStack(spacing: 10) {
          Button { answer(true) } label: { IconLabel(t("remote.codeSame"), .check) }.buttonStyle(DigitsButton(main: true))
          Button { answer(false) } label: { IconLabel(t("remote.codeDiff"), .close) }.buttonStyle(DigitsButton(main: false))
        }
        .padding(.top, 4)
      }
      .padding(22).frame(maxWidth: 520, alignment: .leading).foregroundStyle(Color.schildInk).background { YellowPlate(corners: .init(topLeading: 10, bottomLeading: 10, bottomTrailing: 10, topTrailing: 10)) }
      .padding(16).padding(.top, 24).frame(maxWidth: .infinity)
    }
    .background { Pegboard().ignoresSafeArea() }
  }
}
/// Auf Gelb gilt in beiden Themen dasselbe dunkle Grün
private struct DigitsButton: ButtonStyle {
  let main: Bool
  func makeBody(configuration c: Configuration) -> some View {
    c.label.font(.body.weight(.semibold)).foregroundStyle(main ? .white : Color.schildInk).frame(maxWidth: .infinity, minHeight: 50)
      .background { RoundedRectangle(cornerRadius: 7).fill(Color(uiColor: UIColor(rgb: main ? 0x143F2D : 0x4B4205))); RoundedRectangle(cornerRadius: 6).fill(Color(uiColor: UIColor(rgb: main ? 0x1E5B41 : 0xFFF1BF))).padding(1).padding(.bottom, c.isPressed ? 0 : 1) }
      .offset(y: c.isPressed ? 1 : 0)
  }
}

/// Vier Winkel, dazwischen der Code
private struct Viewfinder: Shape {
  func path(in r: CGRect) -> Path {
    var p = Path(); let l = r.width * 0.2
    for (x, y, dx, dy) in [(r.minX, r.minY, l, l), (r.maxX, r.minY, -l, l), (r.maxX, r.maxY, -l, -l), (r.minX, r.maxY, l, -l)] { p.move(to: CGPoint(x: x + dx, y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + dy)) }
    return p
  }
}

/// Welcher Code zählt. Derselbe erst wieder, wenn er kurz aus dem Bild war: Wer nach einem Fehlschlag noch darauf hält, wählte sonst ohne Ende. Ein Wackler ist kein Wegsehen.
struct Sight {
  private var last = "", away: ContinuousClock.Instant?
  /// Ein Blick der Kamera, `nil` ohne Code. Sie meldet das nur, wenn sich etwas ändert.
  mutating func reads(_ s: String?, now: ContinuousClock.Instant = .now) -> Bool {
    guard let s else { if away == nil { away = now }; return false }
    let gone = away.map { $0.duration(to: now) > .seconds(2) } ?? false
    away = nil
    guard s != last || gone else { return false }
    last = s; return true
  }
}

/// Kamera, die nur QR-Codes liest. Kein Bild verlässt sie, kein Code wird protokolliert.
private struct ScannerView: UIViewRepresentable {
  let found: (String?) -> Void
  func makeUIView(context: Context) -> Preview { let v = Preview(); context.coordinator.start(v); return v }
  func updateUIView(_ v: Preview, context: Context) { context.coordinator.found = found }
  static func dismantleUIView(_ v: Preview, coordinator: Reader) { coordinator.stop() }
  func makeCoordinator() -> Reader { Reader(found) }
  final class Preview: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var video: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    override func layoutSubviews() {
      super.layoutSubviews()
      let angle: CGFloat = switch window?.windowScene?.effectiveGeometry.interfaceOrientation { case .landscapeRight: 0; case .landscapeLeft: 180; case .portraitUpsideDown: 270; default: 90 }
      if let c = video.connection, c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
    }
  }
  final class Reader: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    var found: (String?) -> Void
    private let session = AVCaptureSession(), queue = DispatchQueue(label: "scanner")
    init(_ f: @escaping (String?) -> Void) { found = f }
    @MainActor func start(_ v: Preview) {
      v.video.session = session; v.video.videoGravity = .resizeAspectFill
      queue.async { [self] in
        guard let d = AVCaptureDevice.default(for: .video), let i = try? AVCaptureDeviceInput(device: d), session.canAddInput(i) else { return }
        session.addInput(i)
        let o = AVCaptureMetadataOutput()
        guard session.canAddOutput(o) else { return }
        session.addOutput(o); o.setMetadataObjectsDelegate(self, queue: .main)
        if o.availableMetadataObjectTypes.contains(.qr) { o.metadataObjectTypes = [.qr] }
        // Ein dichter Code will groß im Bild stehen, scharf sieht die Kamera aber erst ab einem Mindestabstand: Den Rest macht der Zoom
        if d.minimumFocusDistance > 0, (try? d.lockForConfiguration()) != nil {
          let near = 60 / 0.6 / (2 * tan(Double(d.activeFormat.videoFieldOfView) * .pi / 360)), zoom = Double(d.minimumFocusDistance) / near
          d.videoZoomFactor = CGFloat(min(max(1, zoom), 3, Double(d.maxAvailableVideoZoomFactor))); d.unlockForConfiguration()
        }
        session.startRunning()
      }
    }
    func stop() { queue.async { [session] in session.stopRunning() } }
    func metadataOutput(_ o: AVCaptureMetadataOutput, didOutput objs: [AVMetadataObject], from c: AVCaptureConnection) {
      found((objs.first as? AVMetadataMachineReadableCodeObject)?.stringValue)
    }
  }
}
