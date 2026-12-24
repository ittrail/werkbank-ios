import AVKit
import SwiftUI
import WerkbankKern

/// Eine Aufnahme: Ton und Bild auf einer Zeitachse, darunter Screenshots und Transkript
struct MeetingScreen: View {
  let id: String, project: String
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.scenePhase) private var phase
  @State private var player: MeetingPlayer?
  @State private var pieces: [Piece] = []
  @State private var renaming = false
  @State private var name = ""
  var body: some View {
    let _ = store.finds
    if let m = store.client.meetings(project: project).first(where: { $0.id == id }) { screen(m) }
    else { Page { HeadTitle(t("common.meeting")) } trail: {} content: { Blank(t("media.meetingGone"), t("app.meetingGoneText")).frame(maxHeight: .infinity, alignment: .top) } }
  }
  private func screen(_ m: Meeting) -> some View {
    let r = store.rights(id)
    return Page {
      VStack(alignment: .leading, spacing: 1) { Text(m.name).font(.engraved(17, .headline)).lines(2).accessibilityAddTraits(.isHeader); Text("\(Wording.when(m.at)), \(m.durationS > 0 ? Wording.length(m.durationS) : t("media.lengthUnknown"))").font(.footnote).lines(1) }
    } trail: {
      if r.work {
        Menu {
          Button { name = m.name; renaming = true } label: { MenuItem(t("media.rename"), .pen) }
          Button(role: .destructive) { ask(m) } label: { MenuItem(t("media.toBin"), .trash) }
        } label: { Icon(.dots, 20).frame(width: 44, height: 44).contentShape(.rect) }.accessibilityLabel(t("media.more"))
      }
    } content: {
      VStack(spacing: 0) {
        ScrollView {
          VStack(alignment: .leading, spacing: 24) {
            if !r.online, let why = store.why(r, project) { Note(why) }
            if let player { PlayerView(player: player) }
            if !m.shots.isEmpty { shots(m) }
            transcript(m, r)
          }
          .frame(maxWidth: 860).padding(16).frame(maxWidth: .infinity)
        }
        if r.work { Button { nav.sheet = .give(.meeting(m)) } label: { IconLabel(t("media.giveAgent"), .give) }.buttonStyle(.plate(wide: !nav.wide)).bar().padding(.horizontal, 16).padding(.vertical, 9).frame(maxWidth: .infinity).background(Color.tisch2).overlay(alignment: .top) { Color.linie.frame(height: 1) } }
      }
    }
    .onAppear { if player == nil, !(m.audio.isEmpty && m.videos.isEmpty && m.shots.isEmpty) { player = MeetingPlayer(m) { [client = store.client] f in URL(string: client.mediaUrl(kind: .meeting, id: m.id, rel: f)) } } }
    .onDisappear { player?.pause() }
    // Im Hintergrund spielt iOS sie nicht weiter. Dann bleibt sie stehen, wo man aufgehört hat zu hören.
    .onChange(of: phase) { if phase == .active { player?.refresh() } else if phase == .background { player?.pause() } }
    .task(id: r.online) {
      guard m.hasText, r.online, pieces.isEmpty, let s = try? await store.client.meetingText(meeting: m.id) else { return }
      pieces = await Task.detached { Markup.pieces(s) }.value
    }
    .alert(t("media.rename"), isPresented: $renaming) {
      TextField(t("media.nameLabel"), text: $name)
      Button(t("common.save")) { let n = name; Task { do { let to = try await store.client.renameMeeting(meeting: m.id, name: n); nav.swap(.meeting(m.id, project: project), for: .meeting(to, project: project)) } catch { store.fail(error) } } }
      Button(t("common.cancel"), role: .cancel) {}
    }
  }
  private func ask(_ m: Meeting) {
    nav.question = Question(title: t("app.meetingBin", ["name": m.name]), text: t("app.meetingBinText"), go: t("menus.toBin"), keep: t("common.cancel")) { [store, nav] in
      Task { await store.act { if try await $0.removeMeeting(meeting: m.id) { await nav.drop { if case .meeting(m.id, _) = $0 { true } else { false } } } } }
    }
  }
  private func shots(_ m: Meeting) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle(t("media.screenshots"))
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14, alignment: .top)], alignment: .leading, spacing: 16) {
        ForEach(m.shots, id: \.id) { x in
          Button { player?.seek(x.atS) } label: {
            VStack(alignment: .leading, spacing: 6) {
              ShotImage(meeting: m.id, file: x.annotated.nonEmpty ?? x.file).aspectRatio(16 / 10, contentMode: .fit).background(Color.tisch3).clipShape(.rect(cornerRadius: 6)).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.linie) }
              Text("\(Text(Wording.length(x.atS)).font(.subheadline.weight(.semibold)).monospacedDigit())  \(x.description.nonEmpty ?? t("media.noCaption"))").font(.subheadline).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Color.ink).contentShape(.rect)
          }
          .buttonStyle(RowStyle()).accessibilityElement(children: .ignore).accessibilityLabel("\(t("media.screenshotAt", ["time": Wording.length(x.atS)])), \(x.description.nonEmpty ?? t("media.noCaption"))").accessibilityAddTraits(.isButton)
        }
      }
    }
  }
  @ViewBuilder private func transcript(_ m: Meeting, _ r: Rights) -> some View {
    if m.hasText || !m.audio.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        SectionTitle(t("media.transcript"))
        if m.hasText { ForEach(pieces) { PieceView(piece: $0) } }
        else if r.work {
          Text(t("media.transcriptMissing")).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
          Button { Task { do { let f = try await store.client.meetingProtocol(meeting: m.id); store.drafts["neu:" + project] = t("media.transcribePrompt", ["file": f]); nav.sheet = .newAgent(project: project, cwd: nil) } catch { store.fail(error) } } } label: { IconLabel(t("media.transcribe"), .agents) }.buttonStyle(.plate)
        } else { Text(t("media.transcriptNone")).foregroundStyle(Color.ink2) }
      }
    }
  }
}

private struct ShotImage: View {
  let meeting: String, file: String
  @Environment(Store.self) private var store
  @Environment(NetworkState.self) private var network
  @State private var image: UIImage?
  var body: some View {
    ZStack { if let image { Image(uiImage: image).resizable().scaledToFit() } else { Icon(.assets, 24).foregroundStyle(Color.ink2) } }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .task(id: network.sparing) { guard image == nil, !network.sparing, let p = try? await store.client.file(kind: .meeting, id: meeting, rel: file) else { return }; image = await Task.detached { UIImage(contentsOfFile: p)?.preparingForDisplay() }.value }
  }
}

private struct PlayerView: View {
  @Bindable var player: MeetingPlayer
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let m = player.meeting
    VStack(alignment: .leading, spacing: 12) {
      if let v = m.videos[safe: player.area] {
        ZStack {
          Color.black
          if player.at < v.startS || player.at > v.stopS {
            VStack(spacing: 10) {
              Text(player.at < v.startS ? t("media.videoStarts", ["time": Wording.length(v.startS)]) : t("media.videoEnded", ["time": Wording.length(v.stopS)])).foregroundStyle(.white).multilineTextAlignment(.center).minimumScaleFactor(0.5)
              Button(t("media.toVideoStart")) { player.seek(v.startS) }.buttonStyle(.plate)
            }
            // Das Bild gibt den Platz vor, hier kann nichts nach unten wachsen
            .bar()
            .padding()
          } else if let p = player.video { PlayerLayer(player: p) }
        }
        .aspectRatio(CGFloat(max(1, v.width)) / CGFloat(max(1, v.height)), contentMode: .fit).frame(minHeight: 170).clipShape(.rect(cornerRadius: 6))
      }
      if m.videos.count > 1 { Segments(label: t("media.screenArea"), options: m.videos.indices.map { ($0, t("media.area", ["n": $0 + 1])) }, value: $player.area) }
      let own = type.isAccessibilitySize
      HStack(spacing: 12) {
        Button { player.toggle() } label: { Icon(player.playing ? .pause : .play, 18, filled: !player.playing).frame(width: 26, height: 24) }.buttonStyle(.plate(.main)).keyboardShortcut(.space, modifiers: []).accessibilityLabel(t(player.playing ? "media.pause" : "media.play"))
        Text(Wording.length(player.at)).monospacedDigit().lineLimit(1).fixedSize().font(.subheadline)
        // Neben zwei sehr großen Zeiten bliebe von ihm nur ein Strich
        if own { Spacer(minLength: 0) } else { Axis(player: player) }
        Text(Wording.length(player.end)).monospacedDigit().lineLimit(1).fixedSize().font(.subheadline).foregroundStyle(Color.ink2)
      }
      if own { Axis(player: player) }
      if !m.attention.isEmpty || !m.shots.isEmpty || !m.videos.isEmpty {
        FlowRow(spacing: 16) {
          if !m.attention.isEmpty { legend(t("media.legendImportant")) { Color.gruen.frame(width: 14, height: 8) } }
          if !m.shots.isEmpty { legend(t("media.legendScreenshot")) { Color.ink.frame(width: 2, height: 14) } }
          if !m.videos.isEmpty { legend(t("media.legendVideo")) { Color.linie2.frame(width: 14, height: 4) } }
        }
      }
    }
  }
  private func legend(_ s: String, @ViewBuilder _ mark: () -> some View) -> some View { HStack(spacing: 7) { mark(); Text(s).font(.footnote).foregroundStyle(Color.ink2) }.accessibilityElement(children: .combine) }
}
private struct Axis: View {
  let player: MeetingPlayer
  var body: some View {
    let m = player.meeting, end = player.end
    GeometryReader { g in
      let w = g.size.width, x = { (s: Double) in w * CGFloat(s / end) }
      ZStack(alignment: .leading) {
        Color.tisch3.frame(height: 8).clipShape(.rect(cornerRadius: 3))
        ForEach(m.videos, id: \.id) { v in Color.linie2.frame(width: max(2, x(v.stopS - v.startS)), height: 4).offset(x: x(v.startS), y: 9) }
        ForEach(Array(m.attention.enumerated()), id: \.offset) { _, a in Color.gruen.frame(width: max(3, x(a.endS - a.startS)), height: 8).offset(x: x(a.startS)) }
        ForEach(m.shots, id: \.id) { s in Color.ink.frame(width: 2, height: 16).offset(x: x(s.atS) - 1) }
        RoundedRectangle(cornerRadius: 2).fill(Color.ink).frame(width: 5, height: 28).offset(x: x(player.at) - 2.5)
      }
      .frame(height: 44).contentShape(.rect).gesture(DragGesture(minimumDistance: 0).onChanged { player.seek(Double($0.location.x / w) * end) })
    }
    .frame(height: 44).accessibilityElement().accessibilityLabel(t("media.timeline")).accessibilityValue(Wording.length(player.at)).accessibilityAdjustableAction { player.seek(player.at + ($0 == .increment ? 15 : -15)) }
  }
}
private struct PlayerLayer: UIViewRepresentable {
  let player: AVPlayer
  final class V: UIView { override class var layerClass: AnyClass { AVPlayerLayer.self } }
  func makeUIView(context: Context) -> V { let v = V(); (v.layer as! AVPlayerLayer).player = player; return v }
  func updateUIView(_ v: V, context: Context) { (v.layer as! AVPlayerLayer).player = player }
}

/// Reiht nebeneinander und bricht um, wenn es zu eng wird
struct FlowRow: Layout {
  var spacing: CGFloat = 8
  func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(p.width ?? .infinity, subviews).size }
  func placeSubviews(in b: CGRect, proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) { for (i, o) in place(b.width, subviews).spots.enumerated() { subviews[i].place(at: CGPoint(x: b.minX + o.x, y: b.minY + o.y), proposal: ProposedViewSize(width: min(b.width, subviews[i].sizeThatFits(.unspecified).width), height: nil)) } }
  private func place(_ w: CGFloat, _ s: Subviews) -> (size: CGSize, spots: [CGPoint]) {
    var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0, out: [CGPoint] = []
    for v in s {
      let d = v.sizeThatFits(ProposedViewSize(width: w.isFinite ? min(w, v.sizeThatFits(.unspecified).width) : nil, height: nil))
      if x > 0, x + d.width > w { x = 0; y += row + spacing * 0.5; row = 0 }
      out.append(CGPoint(x: x, y: y)); x += d.width + spacing; row = max(row, d.height); widest = max(widest, x - spacing)
    }
    return (CGSize(width: widest, height: y + row), out)
  }
}
