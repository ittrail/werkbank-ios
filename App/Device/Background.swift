import BackgroundTasks
import UIKit
import WerkbankKern
@preconcurrency import UserNotifications

/// Hintergrund ohne Schönreden: iOS lässt der App nach dem Wegwischen ein paar Sekunden, dann ist Schluss. Die Restzeit hält die Leitung, danach wird sauber
/// aufgelegt. Später weckt das System die App, wann es will; dann sieht sie kurz nach und meldet örtlich, wer auf dich wartet. Einen Server, der weckt, gibt es nicht.
@MainActor final class Background {
  static let task = "at.ittrail.werkbank.nachsehen"
  private let settings: Settings, store: () -> Store?, opened: () async -> Store?
  private var hold = UIBackgroundTaskIdentifier.invalid
  private var told: Set<String> = []
  private var last: Task<Void, Never>?
  /// Ist die App vorne? Der Kern erfährt es auch dann, wenn er beim Öffnen noch nicht da war oder gerade im Hintergrund nachsah.
  private var front = false

  /// `opened` wartet, bis der Kern steht: Im Hintergrund geweckt, gibt es ihn noch nicht
  init(_ s: Settings, store: @escaping () -> Store?, opened: @escaping () async -> Store?) { settings = s; self.store = store; self.opened = opened }

  func leave() {
    front = false
    guard let store = self.store(), hold == .invalid else { return }
    told = Set(store.needs.map(\.id))
    hold = UIApplication.shared.beginBackgroundTask(withName: "leitung") { [weak self] in MainActor.assumeIsolated { self?.hangUp() } }
    // Nicht bis zum letzten Augenblick warten: Auflegen und Sichern brauchen selbst einen Moment. Und nie länger als 25 Sekunden, auch wenn iOS einmal mehr gäbe: Wer so lange weg ist, kommt nicht gleich wieder.
    let since = ContinuousClock.now
    Task { [weak self] in
      while let self, self.hold != .invalid { if UIApplication.shared.backgroundTimeRemaining < 5 || since.duration(to: .now) > .seconds(25) { self.hangUp(); break }; try? await Task.sleep(for: .seconds(1)) }
    }
    plan()
  }
  func enter() {
    front = true; release(); resume()
    let c = UNUserNotificationCenter.current(); c.removeAllDeliveredNotifications(); c.setBadgeCount(0) { _ in }
  }
  func resume() { if front { store()?.back(); _ = line(true) } }
  /// Auflegen und wieder Aufnehmen streng nacheinander und abseits des Hauptfadens, denn der Kern sichert dabei auf die Platte
  private func line(_ on: Bool) -> Task<Void, Never>? {
    guard let c = store()?.client else { return nil }
    let before = last, next = Task.detached { await before?.value; c.foreground(on: on) }
    last = next; return next
  }
  private func hangUp() {
    let h = hold; hold = .invalid
    // Sofort einreihen: Kommt man gerade jetzt zurück, muss das Auflegen vor dem Aufnehmen stehen. Und erst wenn alles gesichert ist, darf iOS die App anhalten.
    let done = line(false)
    Task { await done?.value; if h != .invalid { UIApplication.shared.endBackgroundTask(h) } }
  }
  private func release() { guard hold != .invalid else { return }; let h = hold; hold = .invalid; UIApplication.shared.endBackgroundTask(h) }

  // MARK: Gelegentlich nachsehen

  func plan() {
    guard settings.notify, store()?.demo == false else { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.task); return }
    let r = BGAppRefreshTaskRequest(identifier: Self.task); r.earliestBeginDate = .now.addingTimeInterval(15 * 60)
    try? BGTaskScheduler.shared.submit(r)
  }
  func look() async {
    plan()
    guard settings.notify, let store = await opened(), !store.demo, !front else { return }
    // Am Ende legt das Nachsehen wieder auf. Wer die App inzwischen geöffnet hat, säße sonst vor „Verbunden“, und nichts ginge mehr.
    let found = await store.client.glance(seconds: 20); resume()
    await tell(found.filter { !told.contains($0.id) }, badge: found.count)
    told.formUnion(found.map(\.id))
  }

  // MARK: Melden

  /// Meldet dasselbe wie am Desktop: wartet oder fertig. Titel nur auf Wunsch, denn das liest am Sperrbildschirm jeder.
  /// Wer die App inzwischen geöffnet hat, sieht es selbst: Eine Zahl am Symbol, die erst danach käme, bliebe stehen.
  func tell(_ sessions: [Session], badge: Int) async {
    guard settings.notify, UIApplication.shared.applicationState != .active else { return }
    let c = UNUserNotificationCenter.current()
    try? await c.setBadgeCount(badge)
    for s in sessions.prefix(4) {
      let n = UNMutableNotificationContent()
      n.title = settings.notifyNames ? s.title : t("app.notifyPlain")
      if settings.notifyNames { n.body = s.state == .done ? t("sidebar.done") : Wording.state(s.state) }
      n.sound = .default; n.threadIdentifier = "braucht-dich"; n.userInfo = ["session": s.id]
      try? await c.add(UNNotificationRequest(identifier: s.id, content: n, trigger: nil))
    }
  }
  static func ask() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false }
}
