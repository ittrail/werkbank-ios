import UIKit
import WerkbankKern

/// Startwerte für Bildschirmfotos und UI-Prüfungen: `-demo voll -lang de -open session:demo-1`. Sie wirken nur auf das Beispiel, nie auf echte Verbindungen.
@MainActor struct Launch {
  private let args = ProcessInfo.processInfo.arguments
  private func value(_ key: String) -> String? { args.firstIndex(of: "-\(key)").flatMap { args[safe: $0 + 1] } }
  var scene: String? { value("demo") }
  var lang: String? { scene == nil ? nil : value("lang") }

  /// Öffnet die genannten Ansichten der Reihe nach. Kennungen gelten auch ohne ihren Anfang: `demo-1` meint `@…~demo-1`.
  func go(_ store: Store, _ nav: Nav) {
    for x in value("open")?.split(separator: ",") ?? [] {
      let w = x.split(separator: ":").map(String.init), id = w[safe: 1] ?? ""
      func project(_ s: String) -> Project? { store.projects.first { $0.id.hasSuffix(s) } }
      func session(_ s: String) -> Session? { store.client.sessions().first { $0.id.hasSuffix("~" + s) } }
      func asset(_ s: String) -> Asset? { store.projects.lazy.flatMap { store.client.assets(project: $0.id) }.first { $0.id.hasSuffix("~" + s) } }
      switch w[0] {
      case "session": if let s = session(id) { nav.open(.session(s.id)) }
      case "project": if let p = project(id) { nav.open(.project(p.id, w[safe: 2].flatMap(Area.init) ?? .agents)) }
      case "asset": if let a = asset(id) { nav.open(.asset(a.id)) }
      case "meeting": for p in store.projects { if let m = store.client.meetings(project: p.id).first(where: { $0.id.hasSuffix("~" + id) }) { nav.open(.meeting(m.id, project: p.id)) } }
      case "app": for p in store.projects { if let a = store.client.apps(project: p.id).first(where: { $0.id.hasSuffix("~" + id) }) { nav.open(.web(project: p.id, url: a.url, title: a.title)) } }
      case "connections": nav.open(.connections)
      case "settings": nav.open(.settings)
      case "usage": nav.open(.usage)
      case "licences": nav.open(.licences)
      case "projects": nav.tab = .projects
      case "search": nav.seek = w[safe: 1]; if nav.wide { nav.jumping = true } else { nav.tab = .search }
      case "beside": nav.openBeside()
      case "filter": store.filter = project(id)?.id
      case "pair": nav.sheet = .pair
      case "keys": nav.sheet = .keys
      case "paste":
        // Mit „keys“ erst, wenn die Tastatur offen ist: So kommt die Frage beim Tippen
        let ask = Sheet.paste(Pasting(text: "cd lager\nnpm test\nnpm start", runs: 2) { _ in })
        if id == "keys" { Task { for await _ in NotificationCenter.default.notifications(named: UIResponder.keyboardDidShowNotification).map({ _ in }) { nav.sheet = ask; return } } } else { nav.sheet = ask }
      case "agent": nav.sheet = .newAgent(project: project(id)?.id, cwd: nil)
      case "newproject": nav.sheet = .newProject
      case "edit": if let p = project(id) { nav.sheet = .editProject(p.id) }
      case "give": if let a = asset(id) { nav.sheet = .give(.asset(a)) }
      case "move": if let s = session(id) { nav.sheet = .move(s.id) }
      case "contact": if let p = project(id) { nav.sheet = .contact(project: p.id, store.client.contacts(project: p.id).first) }
      case "site": if let p = project(id) { nav.sheet = .site(project: p.id, store.client.sites(project: p.id).first) }
      case "plan": if let p = project(id) { nav.sheet = .plan(project: p.id, store.client.plans(project: p.id).first { $0.id.hasSuffix("~" + (w[safe: 2] ?? "-")) }) }
      // „spot:Blitzableiter“: die erste Fundstelle in Claudes Antworten
      case "spot": Task { if let h = try? await store.client.searchAnswers(query: id).first { nav.open(.session(h.sessionId), spot: Spot(before: h.before, at: h.at, query: id)) } }
      case "link": if let p = project(id) { nav.sheet = .link(project: p.id, nil) }
      default: break
      }
    }
  }
}
