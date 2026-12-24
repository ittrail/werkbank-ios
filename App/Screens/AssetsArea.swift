import PhotosUI
import SwiftUI
import WerkbankKern

/// Assets: Bilder und Videos als Raster, Dokumente darunter als Liste
struct AssetsArea: View {
  let project: Project
  /// Zum Auswählen statt zum Öffnen
  var pick: ((Asset) -> Void)?
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @State private var origin: Author?
  @State private var query = ""
  @State private var limit = 60
  @State private var adding = false
  @State private var photos = false
  @State private var chosen: [PhotosPickerItem] = []
  @State private var uploads = UploadModel()
  @State private var dropping = false
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let _ = store.finds
    let all = store.client.assets(project: project.id), work = store.rights(project.id).work
    let hit = all.filter { (origin == nil || $0.by == origin) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) }
    let media = hit.filter { $0.kind == .image || $0.kind == .video }, docs = hit.filter { $0.kind != .image && $0.kind != .video }
    VStack(spacing: 0) {
      UploadStrip(model: uploads)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          if all.isEmpty { Blank(t("project.assetsEmpty"), t("app.assetsEmptyText")) } else {
            VStack(spacing: 10) {
              Segments(label: t("project.origin"), options: [(Author?.none, t("project.originAll")), (.some(.you), t("project.originYou")), (.some(.claude), t("project.originClaude"))], value: $origin)
              if all.count > 12 { SearchField(text: $query, hint: t("project.assetsFilter")) }
            }
            .frame(maxWidth: 520).padding(.horizontal, 16).padding(.vertical, 14)
          }
          if !all.isEmpty, hit.isEmpty { Text(t("project.assetsNoMatch")).foregroundStyle(Color.ink2).padding(.horizontal, 16) }
          if !media.isEmpty {
            SectionTitle(t("project.images")).padding(.horizontal, 16).padding(.bottom, 8)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 280 : 148, maximum: type.isAccessibilitySize ? 420 : 240), spacing: 10, alignment: .top)], spacing: 14) {
              ForEach(media.prefix(limit), id: \.id) { a in Button { open(a) } label: { AssetTile(asset: a) }.buttonStyle(RowStyle()).pulls(pick == nil ? .asset(a) : nil).contextMenu { AssetMenu(asset: a) } }
            }
            .padding(.horizontal, 16)
            if media.count > limit { Button(t("project.moreImages", ["n": media.count - limit])) { limit += 120 }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.gruen).frame(minHeight: 48).buttonStyle(.plain).padding(.horizontal, 16) }
          }
          if !docs.isEmpty {
            SectionTitle(t("project.documents")).padding(.horizontal, 16).padding(.top, 24).padding(.bottom, 4)
            ForEach(docs, id: \.id) { a in Button { open(a) } label: { AssetRow(asset: a).padding(.horizontal, 16) }.buttonStyle(RowStyle()).pulls(pick == nil ? .asset(a) : nil).contextMenu { AssetMenu(asset: a) } }
          }
          if work, pick == nil {
            Menu {
              Button { photos = true } label: { MenuItem(t("app.fromPhotos"), .assets) }
              Button { adding = true } label: { MenuItem(t("app.file"), .doc) }
            } label: { IconLabel(t("project.assetsAdd"), .plus) }.buttonStyle(.plate).padding(16)
          }
        }
        .padding(.bottom, 20)
      }
      .scrollDismissesKeyboard(.immediately)
    }
    .overlay { if dropping { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.gruen, lineWidth: 3).padding(4).allowsHitTesting(false) } }
    .onDrop(of: work && pick == nil ? [.data, .image, .fileURL] : [], isTargeted: $dropping) { items in Task { await uploads.take(items, project: project.id, store: store) { _ in } }; return true }
    .fileImporter(isPresented: $adding, allowedContentTypes: [.data], allowsMultipleSelection: true) { r in
      if case .success(let l) = r { let own = UploadModel.own(l, store); Task { for u in own { await uploads.send(u, project: project.id, store: store) { _ in } } } }
    }
    .photosPicker(isPresented: $photos, selection: $chosen, matching: .images)
    .onChange(of: chosen) { _, new in
      guard !new.isEmpty else { return }
      chosen = []
      Task { for u in await UploadModel.own(new, store) { await uploads.send(u, project: project.id, store: store) { _ in } } }
    }
  }
  private func open(_ a: Asset) { if let pick { pick(a) } else { nav.open(.asset(a.id)) } }
}

struct AssetTile: View {
  let asset: Asset
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Thumb(asset: asset).aspectRatio(4 / 3, contentMode: .fit).frame(maxWidth: .infinity).background(Color.tisch3).clipShape(.rect(cornerRadius: 6)).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.linie) }
      VStack(alignment: .leading, spacing: 1) {
        Text(asset.name).font(.subheadline.weight(.medium)).lines(1).truncationMode(.middle)
        Text([asset.by == .you ? t("media.fromYou") : t("media.fromClaude"), Wording.ago(asset.at)].joined(separator: ", ")).font(.footnote).foregroundStyle(Color.ink2).lines(1)
      }
    }
    .foregroundStyle(Color.ink).contentShape(.rect).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
  }
}
/// Vorschaubild. Lädt erst, wenn es ins Bild kommt, und nicht über Mobilfunk, wenn gespart werden soll.
struct Thumb: View {
  let asset: Asset
  @Environment(Store.self) private var store
  @Environment(NetworkState.self) private var network
  @State private var image: UIImage?
  @State private var failed = false
  var body: some View {
    ZStack {
      if let image { Image(uiImage: image).resizable().scaledToFill() }
      else { Icon(Wording.kind(asset.kind), 26).foregroundStyle(Color.ink2) }
      if asset.kind == .video { Icon(.play, 22, filled: true).foregroundStyle(.white).padding(9).background(.black.opacity(0.55), in: .circle) }
    }
    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipped().accessibilityHidden(true)
    .task(id: "\(asset.id)\(asset.at)\(network.sparing)") {
      guard image == nil, asset.kind == .image, !network.sparing else { return }
      guard let path = try? await store.client.file(kind: .thumb, id: asset.id, rel: nil) else { failed = true; return }
      image = await Task.detached(priority: .utility) { UIImage(contentsOfFile: path)?.preparingForDisplay() }.value
    }
  }
}
struct AssetRow: View {
  let asset: Asset
  var body: some View {
    HStack(spacing: 12) {
      Icon(Wording.kind(asset.kind), 20)
      VStack(alignment: .leading, spacing: 2) {
        Text(asset.name).font(.body.weight(.medium)).lines(2)
        Text([asset.by == .you ? t("media.fromYou") : t("media.fromClaude"), Wording.bytes(asset.size)].joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.ink2)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Text(Wording.ago(asset.at)).font(.subheadline).foregroundStyle(Color.ink2).fixedSize()
    }
    .foregroundStyle(Color.ink).padding(.vertical, 10).contentShape(.rect).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
  }
}
struct AssetMenu: View {
  let asset: Asset
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  var body: some View {
    let a = asset, work = store.rights(a.id).work
    if nav.wide { Button { nav.open(.asset(a.id), beside: true) } label: { MenuItem(t("menus.openBeside"), .split) } }
    if work { Button { nav.sheet = .give(.asset(a)) } label: { MenuItem(t("menus.giveToAgent"), .give) } }
    if let s = a.sessionId, store.session(s) != nil { Button { nav.open(.session(s)) } label: { MenuItem(t("app.toSession"), .agents) } }
    if !a.path.isEmpty { Button { copy(a.path, store) } label: { MenuItem(t("menus.copyPath"), .copy) } }
    if work {
      Divider()
      Button(role: a.own ? .destructive : nil) { remove() } label: { MenuItem(t(a.own ? "menus.toBin" : "menus.removeFromList"), a.own ? .trash : .close) }
    }
  }
  private func remove() { let a = asset, store = store, nav = nav; Task { if await store.act({ try await $0.hideAsset(asset: a.id) }) { store.tell(t(a.own ? "menus.inBin" : "menus.assetRemoved", ["name": a.name]), undo: a.id); nav.drop { $0 == .asset(a.id) } } } }
}
