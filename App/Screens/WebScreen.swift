import SwiftUI
import WebKit
import WerkbankKern

/// Eine Web-App, die am PC läuft, durch den Tunnel. Der Zugang steht nur offen, solange sie zu sehen ist.
struct WebScreen: View {
  let project: String, url: String, title: String
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.scenePhase) private var phase
  /// Am Handy heißt niedrig quer. Anders als die Lage des Fensters meldet es sich, wenn es sich ändert: Sonst böte das Menü nach dem Zurückdrehen noch das Hochformat an
  @Environment(\.verticalSizeClass) private var tall
  @State private var web: WebModel
  @State private var error: String?
  init(project: String, url: String, title: String) { self.project = project; self.url = url; self.title = title; _web = State(initialValue: .of(project + "\n" + url)) }
  var body: some View {
    Page {
      HStack(spacing: 11) {
        ProjectMark(project: store.project(project), size: 30)
        VStack(alignment: .leading, spacing: 1) { Text(web.title.nonEmpty ?? title).font(.engraved(17, .headline)).lines(1); Text(host(url) + (URL(string: url)?.port.map { ":\($0)" } ?? "")).font(.footnote).lines(1) }
      }
      .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    } trail: {
      IconButton(.reload, t("browser.reload"), size: 19) { if error != nil { Task { await load() } } else { web.view.reload() } }
      Menu {
        Button { web.view.goBack() } label: { MenuItem(t("browser.back"), .back) }.disabled(!web.canGoBack)
        Button { web.view.goForward() } label: { MenuItem(t("browser.forward"), .forward) }.disabled(!web.canGoForward)
        // Quer ist auch ein Handy breit genug für die Aufteilung des Desktops, darum entscheidet hier das Gerät
        if UIDevice.current.userInterfaceIdiom == .phone { let flat = web.turned || tall == .compact; Button { web.turn(!flat) } label: { MenuItem(t(flat ? "browser.toPortrait" : "browser.toLandscape"), .rotate) } }
        Divider()
        Button { copy(url, store) } label: { MenuItem(t("project.copyAddress"), .copy) }
        Button { nav.sheet = .give(.text(url, project: project)) } label: { MenuItem(t("project.giveAgentMenu"), .give) }
      } label: { Icon(.dots, 20).frame(width: 44, height: 44).contentShape(.rect) }.accessibilityLabel(t("common.moreAbout", ["name": title]))
    } content: {
      ZStack(alignment: .top) {
        WebView(view: web.view, shown: error == nil).ignoresSafeArea(edges: .bottom)
        if let error { Blank(title: t("browser.failed"), text: error) { Button(t("browser.retry")) { Task { await load() } }.buttonStyle(.plate(.main)) }.frame(maxHeight: .infinity, alignment: .top) }
        if web.progress < 1, error == nil { GeometryReader { g in Color.gruen.frame(width: g.size.width * web.progress, height: 3) }.frame(height: 3).accessibilityHidden(true) }
      }
    }
    .asksOutside(web.outside)
    .task { await load() }
    // Nur wer wirklich weg war, hat vielleicht eine neue Adresse. Das Kontrollzentrum oder die Frage nach dem Gesicht laden nichts neu.
    .onChange(of: phase) { _, new in if new == .background { away = true } else if new == .active, away { away = false; Task { await load() } } }
    // „Sobald der PC wieder da ist, geht es hier weiter“: Das gilt auch hier
    .onChange(of: store.project(project)?.offline == true) { was, gone in if was, !gone, error != nil { Task { await load() } } }
    .onChange(of: web.failed) { _, f in if f { error = t("browser.farGone") } }
    .onAppear { web.appear() }
    .onDisappear { web.disappear { [store] in store.client.closeUrls() } }
  }
  @State private var away = false
  private func load() async {
    error = nil
    do { let u = try await store.client.localUrl(project: project, url: url); if let u = URL(string: u) { web.open(u) } } catch { self.error = sentence(loading: error) }
  }
}

@MainActor @Observable final class WebModel: NSObject, WKNavigationDelegate, WKUIDelegate {
  /// Wie viele Web-Apps gerade zu sehen sind: Mit der letzten schließt der Tunnel
  private static var watching = 0
  /// Beim Drehen und Falten entsteht die Seite in der anderen Aufteilung neu. Sie bekommt dann, was schon da ist, statt neu zu laden.
  private static let all = NSMapTable<NSString, WebModel>.strongToWeakObjects()
  static func of(_ key: String) -> WebModel {
    if let m = all.object(forKey: key as NSString) { return m }
    let m = WebModel(); all.setObject(m, forKey: key as NSString); return m
  }
  private var views = 0
  func appear() { views += 1; Self.watching += 1 }
  /// Ob sie wirklich weg ist, zeigt sich erst, wenn sie nicht gleich wiederkommt. So lange bleiben Seite und Zugang stehen.
  func disappear(_ close: @escaping () -> Void) {
    views -= 1; Self.watching -= 1
    Task { try? await Task.sleep(for: .seconds(1)); if Self.watching == 0 { close() }; if views == 0, turned { turn(false) } }
  }
  /// Von hier quer gestellt: Wer die Seite verlässt, hält das Handy wieder hoch
  private(set) var turned = false
  static var scene: UIWindowScene? { UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first }
  func turn(_ flat: Bool) { turned = flat; Self.scene?.requestGeometryUpdate(.iOS(interfaceOrientations: flat ? .landscapeRight : .portrait)) }
  @ObservationIgnored let view: WKWebView
  private(set) var progress = 1.0
  private(set) var canGoBack = false
  private(set) var canGoForward = false
  private(set) var title = ""
  private(set) var failed = false
  @ObservationIgnored private var marks: [NSKeyValueObservation] = []
  @ObservationIgnored private var origin: URL?
  let outside = Outside()
  override init() {
    let c = WKWebViewConfiguration()
    // Anmeldungen und Speicher einer Entwicklungs-App bleiben nicht auf dem Gerät liegen
    c.websiteDataStore = .nonPersistent(); c.allowsInlineMediaPlayback = true
    view = WKWebView(frame: .zero, configuration: c)
    super.init()
    view.navigationDelegate = self; view.uiDelegate = self; view.allowsBackForwardNavigationGestures = true; view.allowsLinkPreview = false; outside.watch(view)
    view.isOpaque = false; view.backgroundColor = .clear
    marks = [
      view.observe(\.estimatedProgress) { [weak self] v, _ in MainActor.assumeIsolated { self?.progress = v.estimatedProgress } },
      view.observe(\.canGoBack) { [weak self] v, _ in MainActor.assumeIsolated { self?.canGoBack = v.canGoBack } },
      view.observe(\.canGoForward) { [weak self] v, _ in MainActor.assumeIsolated { self?.canGoForward = v.canGoForward } },
      view.observe(\.title) { [weak self] v, _ in MainActor.assumeIsolated { self?.title = v.title ?? "" } },
    ]
  }
  /// Steht sie schon unter dieser Adresse da, bleibt sie, wie sie ist, samt allem, was darin eingetippt ist
  func open(_ u: URL) { if origin == u, !failed { return }; origin = u; failed = false; view.load(URLRequest(url: u)) }
  /// Nur die App selbst läuft hier drin. Führt ein Link hinaus, fragt Werkbank und zeigt die ganze Adresse.
  func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
    guard let u = a.request.url, a.targetFrame?.isMainFrame ?? true else { return .allow }
    if u.scheme == "about" || (u.host() == origin?.host() && u.port == origin?.port) { if a.targetFrame == nil { w.load(a.request); return .cancel }; return .allow }
    if a.navigationType == .linkActivated { outside.wants(u) }
    return .cancel
  }
  func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: any Error) { if (e as NSError).code != NSURLErrorCancelled { failed = true } }
  func webViewWebContentProcessDidTerminate(_ w: WKWebView) { w.reload() }
}
struct WebView: UIViewRepresentable {
  let view: WKWebView
  /// Nur durchsichtig behielte die alte Seite hinter dem Hinweis die Tastatur, und nur verborgen läse VoiceOver sie noch vor. Darum kommt sie so lange ganz heraus.
  let shown: Bool
  /// Holt die Seite zu sich, sobald sie ins Fenster kommt. Beim Drehen gibt es kurz zwei solche, und die alte darf sie der neuen nicht wegnehmen.
  final class Frame: UIView {
    let page: WKWebView
    init(_ p: WKWebView) { page = p; super.init(frame: .zero) }
    required init?(coder _: NSCoder) { nil }
    var shown = true { didSet { if shown != oldValue { place() } } }
    override func didMoveToWindow() { super.didMoveToWindow(); place() }
    private func place() {
      if !shown { if page.superview === self { page.removeFromSuperview() } }
      else if window != nil { page.frame = bounds; page.autoresizingMask = [.flexibleWidth, .flexibleHeight]; addSubview(page) }
    }
  }
  func makeUIView(context _: Context) -> Frame { Frame(view) }
  func updateUIView(_ f: Frame, context _: Context) { f.shown = shown }
}
