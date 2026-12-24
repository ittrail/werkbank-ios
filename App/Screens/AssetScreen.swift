import AVKit
import PDFKit
import QuickLook
import SwiftUI
import WebKit
import WerkbankKern

/// Ein Asset im Vollbild: Bilder mit Zoom, Dokumente gesetzt, Videos direkt vom PC, alles andere in der Vorschau des Systems
struct AssetScreen: View {
  let id: String
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @State private var file: URL?
  @State private var text: String?
  @State private var error: String?
  @State private var kept: Asset?
  /// Nach einer Pause können die Adressen im Kern neue sein: Darum wird beim Zurückkommen neu gefragt
  @Environment(\.scenePhase) private var phase
  var body: some View {
    let _ = (store.finds, phase)
    if let a = store.client.asset(id: id) ?? kept { screen(a) } else { Page { HeadTitle(t("common.assets")) } trail: {} content: { Blank(t("media.assetGone"), t("media.assetGoneText")).frame(maxHeight: .infinity, alignment: .top) } }
  }
  private func screen(_ a: Asset) -> some View {
    let r = store.rights(a.id)
    return Page {
      VStack(alignment: .leading, spacing: 1) {
        Text(a.name).font(.engraved(17, .headline)).lines(2).truncationMode(.middle).accessibilityAddTraits(.isHeader)
        Text([a.by == .you ? t("media.fromYou") : t("media.fromClaude"), Wording.ago(a.at), Wording.bytes(a.size)].joined(separator: ", ")).font(.footnote).lines(1)
      }
    } trail: {
      if let file { ShareLink(item: file) { Icon(.share, 20).frame(width: 44, height: 44).contentShape(.rect) }.accessibilityLabel(t("app.share")) }
      Menu { AssetMenu(asset: a) } label: { Icon(.dots, 20).frame(width: 44, height: 44).contentShape(.rect) }.accessibilityLabel(t("common.moreAbout", ["name": a.name]))
    } content: {
      VStack(spacing: 0) {
        content(a, r).frame(maxWidth: .infinity, maxHeight: .infinity)
        if r.work { Button { nav.sheet = .give(.asset(a)) } label: { IconLabel(t("media.giveAgent"), .give) }.buttonStyle(.plate(wide: !nav.wide)).bar().padding(.horizontal, 16).padding(.vertical, 9).frame(maxWidth: .infinity).background(Color.tisch2).overlay(alignment: .top) { Color.linie.frame(height: 1) } }
      }
    }
    .task(id: r.online) { kept = a; await load(a, r) }
  }
  @ViewBuilder private func content(_ a: Asset, _ r: Rights) -> some View {
    if let error { Blank(title: t("app.notShown"), text: error) { Button(t("browser.retry")) { Task { await load(a, r) } }.buttonStyle(.plate) }.frame(maxHeight: .infinity, alignment: .top) }
    else {
      switch a.kind {
      case .markdown: if let text { DocumentView(text: text) } else { wait }
      case .text: if let text { PlainView(text: text) } else { wait }
      case .table: if let text { SheetView(text: text) } else { wait }
      case .html: let u = store.client.mediaUrl(kind: .asset, id: a.id, rel: nil); SealedPage(url: u).id(u)
      case .video, .audio: MediaPlayer(url: store.client.mediaUrl(kind: .asset, id: a.id, rel: nil))
      case .image: if let file { ZoomImage(url: file, name: a.name).ignoresSafeArea(edges: .horizontal) } else { wait }
      case .pdf: if let file { PDFPage(url: file) } else { wait }
      default: if let file { QuickLookView(url: file) } else { wait }
      }
    }
  }
  private var wait: some View { VStack(spacing: 12) { ProgressView(); Text(t("media.reading")).foregroundStyle(Color.ink2) } }
  private func load(_ a: Asset, _ r: Rights) async {
    error = nil
    do {
      switch a.kind {
      case .markdown, .text, .table: if text == nil { text = try await store.client.assetText(asset: a.id) }
      case .html, .video, .audio: if !r.online, let why = store.why(r, a.projectId) { error = why }
      default: if file == nil { file = URL(fileURLWithPath: try await store.client.file(kind: .asset, id: a.id, rel: nil)) }
      }
    } catch { if file == nil, text == nil { self.error = sentence(loading: error) } }
  }
}

/// Markdown-Dokument in derselben Setzung wie der Verlauf
struct DocumentView: View {
  let text: String
  @State private var pieces: [Piece] = []
  var body: some View {
    ScrollView { LazyVStack(alignment: .leading, spacing: 0) { ForEach(pieces) { PieceView(piece: $0) } }.frame(maxWidth: 720).padding(18).frame(maxWidth: .infinity) }
      .task(id: text) { let s = text; pieces = await Task.detached(priority: .userInitiated) { Markup.pieces(s) }.value }
  }
}
/// CSV als Tabelle, die in beide Richtungen rollt. Die Breite der Spalten kommt aus der Länge des Inhalts, damit auch Tausende Zeilen einzeln laden können.
private struct SheetView: View {
  let text: String
  @State private var sheet: Csv?
  @ScaledMetric(relativeTo: .subheadline) private var letter: CGFloat = 8.2
  var body: some View {
    ScrollView([.vertical, .horizontal]) {
      if let sheet {
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
          Section { ForEach(Array(sheet.rows.enumerated()), id: \.offset) { _, r in line(r, sheet, head: false) } } header: { line(sheet.head, sheet, head: true).background(Color.tisch) }
        }
        .padding(.horizontal, 16).padding(.bottom, 16)
      }
    }
    .defaultScrollAnchor(.topLeading).sideways()
    .task(id: text) { let s = text; sheet = await Task.detached(priority: .userInitiated) { Csv(s) }.value }
  }
  private func line(_ cells: [String], _ s: Csv, head: Bool) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 18) {
      ForEach(s.widths.indices, id: \.self) { i in Text(cells[safe: i] ?? "").font(head ? .engraved(15, .subheadline) : .subheadline).textSelection(.enabled).frame(width: CGFloat(s.widths[i]) * letter + 6, alignment: s.numeric[i] ? .trailing : .leading) }
    }
    .padding(.vertical, 9).overlay(alignment: .bottom) { (head ? Color.linie2 : .linie).frame(height: 1) }.accessibilityElement(children: .combine).accessibilityAddTraits(head ? .isHeader : [])
  }
}
struct PlainView: View {
  let text: String
  @State private var parts: [Piece] = []
  var body: some View {
    ScrollView([.vertical, .horizontal]) {
      LazyVStack(alignment: .leading, spacing: 0) { ForEach(parts) { p in if case .text(let s) = p.kind { Text(s).font(.mono(13)).lineSpacing(3).textSelection(.enabled).fixedSize() } } }.padding(16)
    }
    .defaultScrollAnchor(.topLeading).sideways()
    .task(id: text) { let s = text; parts = await Task.detached(priority: .userInitiated) { Markup.plain(s) }.value }
  }
}

/// Bild mit zwei Fingern zu vergrößern; doppelt tippen wechselt zwischen Einpassen und Original
struct ZoomImage: UIViewRepresentable {
  let url: URL, name: String
  func makeUIView(context: Context) -> ZoomScroll { ZoomScroll(image: UIImage(contentsOfFile: url.path), name: name) }
  func updateUIView(_ v: ZoomScroll, context: Context) {}
}
final class ZoomScroll: UIScrollView, UIScrollViewDelegate {
  private let picture: UIImageView
  init(image: UIImage?, name: String) {
    picture = UIImageView(image: image)
    super.init(frame: .zero)
    delegate = self; showsVerticalScrollIndicator = false; showsHorizontalScrollIndicator = false; contentInsetAdjustmentBehavior = .never
    addSubview(picture); picture.isAccessibilityElement = true; picture.accessibilityLabel = name; picture.accessibilityTraits = .image
    let tap = UITapGestureRecognizer(target: self, action: #selector(toggle)); tap.numberOfTapsRequired = 2; addGestureRecognizer(tap)
  }
  required init?(coder: NSCoder) { nil }
  private var last = CGSize.zero
  override func layoutSubviews() {
    super.layoutSubviews()
    if bounds.size != last, let i = picture.image, bounds.width > 0 {
      last = bounds.size
      // Kleine Bilder nicht über ihre wahre Größe aufblasen
      let fit = min(bounds.width / i.size.width, bounds.height / i.size.height)
      minimumZoomScale = min(1, fit); maximumZoomScale = max(4, fit * 6); zoomScale = minimumZoomScale
    }
    let x = max(0, (bounds.width - contentSize.width) / 2), y = max(0, (bounds.height - contentSize.height) / 2)
    if contentInset.left != x || contentInset.top != y { contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x) }
  }
  func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
  func scrollViewDidZoom(_ scrollView: UIScrollView) { setNeedsLayout() }
  @objc private func toggle(_ g: UITapGestureRecognizer) {
    if zoomScale > minimumZoomScale * 1.05 { setZoomScale(minimumZoomScale, animated: !UIAccessibility.isReduceMotionEnabled); return }
    let to = max(1, minimumZoomScale * 2.5), p = g.location(in: picture), s = CGSize(width: bounds.width / to, height: bounds.height / to)
    zoom(to: CGRect(x: p.x - s.width / 2, y: p.y - s.height / 2, width: s.width, height: s.height), animated: !UIAccessibility.isReduceMotionEnabled)
  }
}
struct PDFPage: UIViewRepresentable {
  let url: URL
  func makeUIView(context: Context) -> PDFView { let v = PDFView(); v.autoScales = true; v.backgroundColor = .clear; v.document = PDFDocument(url: url); return v }
  func updateUIView(_ v: PDFView, context: Context) {}
}
struct QuickLookView: UIViewControllerRepresentable {
  let url: URL
  func makeUIViewController(context: Context) -> QLPreviewController { let c = QLPreviewController(); c.dataSource = context.coordinator; return c }
  func updateUIViewController(_ c: QLPreviewController, context: Context) {}
  func makeCoordinator() -> Source { Source(url) }
  final class Source: NSObject, QLPreviewControllerDataSource {
    let url: URL
    init(_ u: URL) { url = u }
    func numberOfPreviewItems(in c: QLPreviewController) -> Int { 1 }
    func previewController(_ c: QLPreviewController, previewItemAt i: Int) -> any QLPreviewItem { url as NSURL }
  }
}
struct MediaPlayer: View {
  let url: String
  @State private var player: AVPlayer?
  var body: some View {
    ZStack { Color.black; if let player { VideoPlayer(player: player) } }
      .onAppear { if player == nil, let u = URL(string: url) { player = AVPlayer(url: u) } }
      .onChange(of: url) { if let player, let u = URL(string: url) { let at = player.currentTime(); player.replaceCurrentItem(with: AVPlayerItem(url: u)); player.seek(to: at) } }
      .onDisappear { player?.pause() }
  }
}
/// Ein HTML-Dokument vom PC. Der Kern gibt ihm Regeln mit, die jedes Netz verbieten; hier kommt es außerdem nicht vom Fleck. Hinaus führt nur eine Frage.
struct SealedPage: View {
  let url: String
  @State private var outside = Outside()
  var body: some View { SealedWeb(url: url, outside: outside).asksOutside(outside) }
}
struct SealedWeb: UIViewRepresentable {
  let url: String, outside: Outside
  func makeUIView(context: Context) -> WKWebView {
    let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent()
    let v = WKWebView(frame: .zero, configuration: c); v.navigationDelegate = context.coordinator; v.allowsLinkPreview = false; outside.watch(v)
    if let u = URL(string: url) { v.load(URLRequest(url: u)) }
    return v
  }
  func updateUIView(_ v: WKWebView, context: Context) {}
  func makeCoordinator() -> Guard { Guard(url, outside) }
  final class Guard: NSObject, WKNavigationDelegate {
    let url: String, outside: Outside
    init(_ u: String, _ o: Outside) { url = u; outside = o }
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
      let to = a.request.url?.absoluteString ?? ""
      if to.hasPrefix(url) || to.hasPrefix("about:") { return .allow }
      if a.navigationType == .linkActivated { outside.wants(a.request.url) }
      return .cancel
    }
  }
}
