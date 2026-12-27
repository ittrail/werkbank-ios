import SwiftUI
import WerkbankKern

/// Aufträge, die der PC zu festen Zeiten selbst beginnt
struct PlansArea: View {
  let project: Project
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  var body: some View {
    let _ = (store.plans, store.sessions)
    let list = store.client.plans(project: project.id), r = store.rights(project.id)
    TableList {
      Group {
        // Kennt der PC das noch nicht, hilft auch kein Knopf
        if r.work, !r.plan { Blank(t("plan.needsUpdate", ["name": r.pc]), t("plan.needsUpdateText")) }
        else if list.isEmpty { Blank(title: t("plan.empty"), text: t("plan.emptyText")) { if r.plan { Button(action: add) { IconLabel(t("plan.add"), .plus) }.buttonStyle(.plate) } } }
      }
      .listRowInsets(.init()).listRowSeparator(.hidden).listRowBackground(Color.tisch)
      ForEach(list, id: \.id) { PlanRow(plan: $0, may: r.plan).plain() }
      if r.plan, !list.isEmpty { AddRow(t("plan.add"), run: add) }
    }
  }
  private func add() { nav.sheet = .plan(project: project.id, nil) }
}

private struct PlanRow: View {
  let plan: Plan, may: Bool
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.dynamicTypeSize) private var type
  @State private var earlier = false
  /// Was gerade zum PC unterwegs ist
  @State private var wish: Bool?
  var body: some View {
    let p = plan, on = wish ?? p.on
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top, spacing: 12) {
        if may { Button(action: edit) { head }.buttonStyle(RowStyle()).accessibilityHint(t("plan.edit")) } else { head.accessibilityElement(children: .combine) }
        if may { Toggle(isOn: Binding(get: { on }, set: turn)) { Text(t("plan.active", ["title": p.title])) }.toggleStyle(PlateToggle()).labelsHidden().frame(minHeight: 44).disabled(wish != nil) }
      }
      if let last = p.runs.first { RunRow(run: last) }
      if p.runs.count > 1 {
        Button { withAnimation(.snappy(duration: 0.2)) { earlier.toggle() } } label: {
          HStack(spacing: 8) { Text(t("plan.before")); Icon(.down, 13).rotationEffect(.degrees(earlier ? 180 : 0)) }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.gruen).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(RowStyle()).accessibilityAddTraits(earlier ? .isSelected : [])
        if earlier { ForEach(p.runs.dropFirst(), id: \.at) { RunRow(run: $0) } }
      }
    }
    .foregroundStyle(Color.ink).padding(.top, 8).padding(.bottom, 10).overlay(alignment: .bottom) { Color.linie.frame(height: 1) }
    .onChange(of: p.on) { wish = nil }
    .contextMenu { if may { menu } }
    .swipeActions(edge: .trailing, allowsFullSwipe: false) { if may { Button(role: .destructive, action: remove) { MenuItem(t("plan.remove"), .close) }; Button(action: edit) { MenuItem(t("plan.edit"), .pen) }.tint(.lackTief) } }
  }
  private var head: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(plan.title).font(.engraved(18, .headline)).foregroundStyle(plan.on ? Color.ink : .ink2)
      Text(Planning.rhythm(plan)).font(.subheadline)
      if let next = Planning.next(plan) { Text(next.prefix(1).uppercased() + next.dropFirst()).font(.subheadline).foregroundStyle(Color.ink2) }
    }
    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
  }
  @ViewBuilder private var menu: some View {
    Button(action: edit) { MenuItem(t("plan.edit"), .pen) }
    Button { turn(!plan.on) } label: { MenuItem(t(plan.on ? "plan.turnOff" : "plan.turnOn"), .plans) }
    Divider()
    Button(action: remove) { MenuItem(t("plan.remove"), .close) }
  }
  private func edit() { nav.sheet = .plan(project: plan.projectId, plan) }
  private func turn(_ on: Bool) { wish = on; Task { [id = plan.id] in if await store.act({ try await $0.setPlan(plan: id, on: on) }) { try? await Task.sleep(for: .seconds(3)) }; wish = nil } }
  private func remove() { store.remove(plan) }
}
extension Store {
  func remove(_ p: Plan) { Task { if await act({ try await $0.removePlan(plan: p.id) }) { tell(t("plan.removed", ["title": p.title]), undo: p.id) } } }
}

/// Ein Lauf: wann, was daraus wurde und der Weg zu seiner Sitzung, solange es sie noch gibt
private struct RunRow: View {
  let run: PlanRun
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    if let s = run.sessionId.flatMap(store.session) {
      Button { nav.open(.session(s.id)) } label: {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 10))
        layout { said; HStack(spacing: 6) { Text(t("plan.openSession")).font(.subheadline.weight(.semibold)); Icon(.chevron, 13) }.foregroundStyle(Color.gruen).fixedSize(horizontal: !type.isAccessibilitySize, vertical: true) }.frame(minHeight: 44).contentShape(.rect)
      }
      .buttonStyle(RowStyle()).accessibilityElement(children: .combine)
    } else { said.padding(.vertical, 6).accessibilityElement(children: .combine) }
  }
  private var said: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(t(key, ["when": Wording.when(run.at)])).font(.subheadline.weight(run.result == .failed ? .semibold : .regular)).foregroundStyle(run.result == .failed ? Color.ink : .ink2)
      if let why = run.why { Text(sentence(why)).font(.footnote).foregroundStyle(Color.ink2) }
    }
    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
  }
  private var key: String { switch run.result { case .started: "plan.started"; case .skipped: "plan.skipped"; case .missed: "plan.missed"; case .failed: "plan.notStarted" } }
}

/// Anlegen und Ändern. Vorgaben wie am Desktop.
struct PlanSheet: View {
  let project: String, plan: Plan?
  @Environment(Store.self) private var store
  @Environment(\.low) private var low
  @Environment(\.dismiss) private var dismiss
  @State private var prompt: String
  @State private var title: String
  @State private var again: Repeat
  @State private var time: Date
  @State private var days: Set<Int32>
  @State private var date: Date
  @State private var trouble: String?
  @State private var busy = false
  @FocusState private var focused: Bool
  private static let kinds: [(Repeat, String)] = [(.daily, "plan.daily"), (.workdays, "plan.workdays"), (.weekly, "plan.weekly"), (.once, "plan.once")]

  init(project: String, plan: Plan?) {
    self.project = project; self.plan = plan
    _prompt = State(initialValue: plan?.prompt ?? ""); _title = State(initialValue: plan?.title ?? ""); _again = State(initialValue: plan?.repeat ?? .workdays)
    _time = State(initialValue: Planning.clock(plan?.time ?? "") ?? Planning.clock("07:00")!); _days = State(initialValue: Set(plan?.days ?? [1])); _date = State(initialValue: Planning.day(plan?.date ?? "") ?? Planning.tomorrow())
  }
  private var input: PlanInput {
    PlanInput(id: plan?.id, projectId: project, title: title, prompt: prompt, time: Planning.time(time), repeat: again, days: days.sorted(), date: Planning.date(date), on: plan?.on ?? true)
  }
  var body: some View {
    let r = store.rights(project)
    SheetPage(title: t(plan == nil ? "plan.newTitle" : "plan.editTitle", ["project": store.project(project)?.name ?? ""]), go: t("common.save"), ready: r.plan, busy: busy, run: save, trouble: trouble) {
      if !r.plan { Note(store.why(r, project) ?? t("plan.needsUpdate", ["name": r.pc])) }
      Labelled(t("plan.prompt"), hint: t("plan.promptHint")) {
        TextField("", text: $prompt, axis: .vertical).lineLimit(low ? 1...3 : 3...10).focused($focused).field(focused: focused).accessibilityLabel(t("plan.prompt"))
      }
      Labelled(t("plan.title"), hint: t("plan.titleHint")) { InputField(label: t("plan.title"), text: $title) }
      Labelled(t("plan.repeat")) {
        Menu { Picker(t("plan.repeat"), selection: $again) { ForEach(Self.kinds, id: \.0) { Text(t($0.1)).tag($0.0) } } } label: {
          HStack { Text(t(Self.kinds.first { $0.0 == again }!.1)).multilineTextAlignment(.leading); Spacer(); Icon(.down, 14).foregroundStyle(Color.ink2) }.foregroundStyle(Color.ink).field()
        }
        .accessibilityLabel(t("plan.repeat")).accessibilityValue(t(Self.kinds.first { $0.0 == again }!.1))
      }
      if again == .weekly { Labelled(t("plan.days")) { Weekdays(days: $days) } }
      if again == .once { DatePicker(selection: $date, displayedComponents: .date) { Text(t("plan.date")).font(.subheadline.weight(.semibold)) }.frame(minHeight: 44) }
      VStack(alignment: .leading, spacing: 2) {
        DatePicker(selection: $time, displayedComponents: .hourAndMinute) { Text(t("plan.time")).font(.subheadline.weight(.semibold)) }.frame(minHeight: 44)
        if !r.pc.isEmpty { Text(t("plan.timeThere", ["name": r.pc])).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true) }
      }
      Text(t("plan.how")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
      if let plan, r.plan { Button { dismiss(); store.remove(plan) } label: { IconLabel(t("plan.remove"), .close) }.buttonStyle(.plate) }
    }
    .tint(.gruen).environment(\.locale, Texts.current.locale)
    .onChange(of: input) { trouble = nil }
  }
  private func save() {
    if let p = store.client.planProblem(plan: input) { say(sentence(p)); return }
    busy = true
    Task { [input] in do { _ = try await store.client.savePlan(plan: input); dismiss() } catch { say(sentence(error)) }; busy = false }
  }
  private func say(_ s: String) { trouble = s; AccessibilityNotification.Announcement(s).post() }
}

/// Montag bis Sonntag, jeder für sich an oder aus. Eine Zeile, solange jede Taste ihre 44 Punkte bekommt.
private struct Weekdays: View {
  @Binding var days: Set<Int32>
  @ScaledMetric(relativeTo: .subheadline) private var least: CGFloat = 44
  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 4) { all }
      LazyVGrid(columns: [GridItem(.adaptive(minimum: least), spacing: 4)], spacing: 4) { all }
    }
    .frame(maxWidth: 480).accessibilityElement(children: .contain).accessibilityLabel(t("plan.days"))
  }
  private var all: some View {
    ForEach(Int32(1)...7, id: \.self) { d in
      let on = days.contains(d)
      Button { if on { days.remove(d) } else { days.insert(d) } } label: {
        Text(Planning.weekday(d, short: true)).font(.subheadline.weight(on ? .semibold : .regular)).foregroundStyle(on ? Color.aufGruen : .ink).fixedSize().frame(minWidth: least, maxWidth: .infinity, minHeight: 44).background(on ? Color.gruen : .tisch3, in: .rect(cornerRadius: 7)).contentShape(.rect)
      }
      .buttonStyle(.plain).hoverEffect(.highlight).accessibilityLabel(Planning.weekday(d)).accessibilityAddTraits(on ? .isSelected : [])
    }
  }
}
