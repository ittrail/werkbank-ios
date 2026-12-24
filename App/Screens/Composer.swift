import PhotosUI
import SwiftUI
import WerkbankKern

/// Das Schreibfeld. Wohin eine Nachricht geht, ist immer klar: Läuft die Sitzung in Werkbank, geht sie hinein; schläft sie, weckt sie sie;
/// läuft sie in einem fremden Terminal, holt man sie zuerst hierher.
struct Composer: View {
  let session: Session
  let pty: String?
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.dynamicTypeSize) private var type
  @Environment(\.low) private var low
  @FocusState private var focused: Bool
  @State private var sent = 0
  @State private var uploads = UploadModel()
  @State private var picking: Picking?
  @State private var photos: [PhotosPickerItem] = []
  @State private var dropping = false
  enum Picking: Identifiable { case camera, photos, files, assets, meetings, contacts; var id: Self { self } }

  var body: some View {
    let r = store.rights(session.id), foreign = session.live.map { !$0.here } ?? false
    VStack(spacing: 0) {
      UploadStrip(model: uploads)
      Group {
        if !r.work { if let why = store.why(r, session.projectId) { Note(why, r.online ? .eye : nil).bar() } }
        else if foreign { elsewhere.bar() }
        else { field }
      }
      .padding(.horizontal, 12).padding(.vertical, 9).frame(maxWidth: 744).frame(maxWidth: .infinity)
    }
    .background(Color.tisch2).overlay(alignment: .top) { Color.linie.frame(height: 1) }
    .sensoryFeedback(.impact(weight: .medium), trigger: sent)
    .modifier(Picker(picking: $picking, photos: $photos, session: session, take: take, insert: insert))
  }

  private var elsewhere: some View {
    let busy = session.live?.status == .busy
    let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
    return layout {
      VStack(alignment: .leading, spacing: 2) {
        Text(t(busy ? "session.externBusy" : "session.extern")).font(.subheadline.weight(.semibold))
        Text(t(busy ? "session.externBusyHint" : "session.externHint")).font(.footnote).foregroundStyle(Color.ink2)
      }
      .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
      if !busy { Button(t("session.bringHere")) { SessionActions(session: session, store: store, nav: nav).bringHere() }.buttonStyle(.plate(.main)) }
    }
  }

  private var text: Binding<String> { Binding { store.drafts[session.id] ?? "" } set: { store.drafts[session.id] = $0.isEmpty ? nil : $0 } }
  private var field: some View {
    let asleep = session.live == nil && pty == nil, sending = store.sending.contains(session.id), held = store.held(session)
    return VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .bottom, spacing: 6) {
        attach
        TextField(text: text, prompt: Text(t(type.isAccessibilitySize ? "ios.shortPrompt" : asleep ? "session.placeholder" : "app.reply")).foregroundStyle(Color.ink2), axis: .vertical) { Text(t("session.message", ["title": session.title])) }.lineLimit(1...(!low ? 6 : type.isAccessibilitySize ? 1 : 2)).focused($focused).font(.body)
          .field(focused: focused).accessibilityLabel(t("session.message", ["title": session.title]))
          .onKeyPress(.return, phases: .down) { k in if k.modifiers.contains(.shift) { return .ignored }; send(); return .handled }
        Button { send() } label: { Group { if sending { ProgressView().tint(.aufGruen) } else { Icon(.send, 20) } }.frame(width: 26, height: 24) }
          .buttonStyle(PlateButton(kind: .main)).disabled(empty || sending || held).accessibilityLabel(t(asleep ? "session.wake" : "session.send"))
      }
      if held, !empty, !(low && type.isAccessibilitySize) { Text(t(session.state == .starting ? "app.sendAfterStart" : "app.sendAfter")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4) }
      if asleep, !low {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
          Text(t("app.asleep")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
          if !empty { Button(t("session.asNewAgent")) { newAgent() }.font(.footnote.weight(.semibold)).foregroundStyle(Color.gruen).frame(minHeight: 32).contentShape(.rect).buttonStyle(RowStyle()).disabled(sending) }
        }
        .padding(.horizontal, 4)
      }
    }
    .overlay { if dropping { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.gruen, lineWidth: 2) } }
    .onDrop(of: [.data, .image, .fileURL], isTargeted: $dropping) { items in Task { await uploads.take(items, project: session.projectId, store: store, done: insert) }; return true }
  }
  private var empty: Bool { (store.drafts[session.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  private var attach: some View {
    Menu {
      if UIImagePickerController.isSourceTypeAvailable(.camera) { Button { picking = .camera } label: { MenuItem(t("app.takePhoto"), .camera) } }
      Button { picking = .photos } label: { MenuItem(t("app.fromPhotos"), .assets) }
      Button { picking = .files } label: { MenuItem(t("app.file"), .doc) }
      Divider()
      Button { picking = .assets } label: { MenuItem(t("common.assets"), .assets) }
      Button { picking = .meetings } label: { MenuItem(t("common.meetings"), .meetings) }
      Button { picking = .contacts } label: { MenuItem(t("common.contacts"), .contacts) }
    } label: { Icon(.plus, 22).foregroundStyle(Color.ink).frame(width: 44, height: 44).contentShape(.rect) }
      .accessibilityLabel(t("app.attach"))
  }

  /// Kommt in die Eingabe, abgeschickt wird erst, wenn du es tust
  private func insert(_ s: String) {
    var d = store.drafts[session.id] ?? ""
    if let c = d.last, !c.isWhitespace { d += " " }
    store.drafts[session.id] = d + s; focused = true
  }
  private func take(_ urls: [URL]) { Task { for u in urls { await uploads.send(u, project: session.projectId, store: store, done: insert) } } }

  private func send() { guard !empty else { return }; Task { [session] in if await store.send(session) { sent += 1 } } }
  private func newAgent() { guard !empty else { return }; Task { [session] in if let id = await store.startAnew(session) { sent += 1; nav.open(.session(id)) } } }
}

/// Alle Wege, etwas beizulegen
private struct Picker: ViewModifier {
  @Binding var picking: Composer.Picking?
  @Binding var photos: [PhotosPickerItem]
  let session: Session, take: ([URL]) -> Void, insert: (String) -> Void
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  private func on(_ p: Composer.Picking) -> Binding<Bool> { Binding { picking == p } set: { if !$0, picking == p { picking = nil } } }
  func body(content: Content) -> some View {
    content
      .onChange(of: picking) { _, p in
        if p != nil { nav.choosing = true; return }
        // Die Auswahl kommt mit dem Schließen oder gleich danach, so lange muss diese Ansicht stehen
        Task { try? await Task.sleep(for: .seconds(1)); if picking == nil { nav.choosing = false } }
      }
      .onDisappear { nav.choosing = false }
      .photosPicker(isPresented: on(.photos), selection: $photos, maxSelectionCount: 10, matching: .any(of: [.images, .videos]))
      .onChange(of: photos) { _, new in
        guard !new.isEmpty else { return }
        photos = []
        Task { take(await UploadModel.own(new, store)) }
      }
      .fileImporter(isPresented: on(.files), allowedContentTypes: [.data], allowsMultipleSelection: true) { r in
        if case .success(let l) = r { take(UploadModel.own(l, store)) }
      }
      .fullScreenCover(isPresented: on(.camera)) { CameraPicker { if let d = $0 { do { take([try Intake.image(d, name: t("app.photoName"))]) } catch { store.tell(t("app.errStorage"), error: true) } } }.ignoresSafeArea() }
      .sheet(isPresented: on(.assets)) { AssetPicker(project: session.projectId) { a in give(a) }.modifier(LowRoom()) }
      .sheet(isPresented: on(.meetings)) { MeetingPicker(project: session.projectId) { m in Task { do { insert(t("session.giveMeetingText", ["file": "\"\(try await store.client.meetingProtocol(meeting: m.id))\""]) + " ") } catch { store.fail(error) } } }.modifier(LowRoom()) }
      .sheet(isPresented: on(.contacts)) { ContactPicker(project: session.projectId) { insert(contactText($0) + " ") }.modifier(LowRoom()) }
  }
  private func give(_ a: Asset) { let s = session.id; Task { do { insert("\"\(try await store.client.assetPath(asset: a.id, session: s))\" ") } catch { store.fail(error) } } }
}
@MainActor func contactText(_ c: Contact) -> String { t("common.contactNote", ["details": [c.name, c.role, c.company, c.email, c.phone, c.note].filter { !$0.isEmpty }.joined(separator: ", ")]) }

/// Kamera des Systems
private struct CameraPicker: UIViewControllerRepresentable {
  let done: (Data?) -> Void
  @Environment(\.dismiss) private var dismiss
  func makeUIViewController(context: Context) -> UIImagePickerController { let c = UIImagePickerController(); c.sourceType = .camera; c.delegate = context.coordinator; return c }
  func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
  func makeCoordinator() -> Coordinator { Coordinator { done($0); dismiss() } }
  final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let done: (Data?) -> Void
    init(_ d: @escaping (Data?) -> Void) { done = d }
    func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo i: [UIImagePickerController.InfoKey: Any]) { done((i[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.95)) }
    func imagePickerControllerDidCancel(_ p: UIImagePickerController) { done(nil) }
  }
}
