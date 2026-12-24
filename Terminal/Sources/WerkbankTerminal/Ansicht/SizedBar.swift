#if canImport(UIKit)
import UIKit

/// Jemand anderes bestimmt die Größe: Der Satz sagt, wer, der Knopf daneben holt sie hierher. Wird es eng, rutscht er unter den Satz.
/// Die Schrift wächst hier nur auf das Anderthalbfache, sonst bliebe auf einem kleinen iPhone vom Terminal nichts übrig. Wer länger drückt, sieht den Satz groß.
final class SizedBar: UIView, UILargeContentViewerInteractionDelegate {
  private enum Shape { case alone, beside, under }
  private static let most: CGFloat = 1.5
  private let label = UILabel(), edge = UIView()
  let take = Cap(.text(""), size: 15, most: SizedBar.most, id: "terminal.takeSize")
  private var shape = Shape.alone { didSet { if shape != oldValue { NSLayoutConstraint.deactivate(shapes[oldValue]!); NSLayoutConstraint.activate(shapes[shape]!) } } }
  private lazy var shapes: [Shape: [NSLayoutConstraint]] = {
    let s = safeAreaLayoutGuide
    return [
      .alone: [label.trailingAnchor.constraint(equalTo: s.trailingAnchor, constant: -12), label.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -11), label.centerYAnchor.constraint(equalTo: centerYAnchor)],
      .beside: [
        label.trailingAnchor.constraint(equalTo: take.leadingAnchor, constant: -12), label.centerYAnchor.constraint(equalTo: centerYAnchor), label.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -8),
        take.trailingAnchor.constraint(equalTo: s.trailingAnchor, constant: -8), take.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 7), take.centerYAnchor.constraint(equalTo: centerYAnchor),
      ],
      .under: [
        label.trailingAnchor.constraint(equalTo: s.trailingAnchor, constant: -12), take.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 7),
        take.leadingAnchor.constraint(equalTo: s.leadingAnchor, constant: 12), take.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
      ],
    ]
  }()

  init() {
    super.init(frame: .zero)
    backgroundColor = Look.lack; edge.backgroundColor = Look.edge; accessibilityIdentifier = "terminal.sizedBy"
    label.numberOfLines = 0; label.textColor = Look.ink; take.accessibilityTraits = .button
    take.setContentHuggingPriority(.required, for: .horizontal); take.setContentCompressionResistancePriority(.required, for: .horizontal)
    label.setContentCompressionResistancePriority(.required, for: .vertical)
    for v in [label, take, edge] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    // So niedrig, wie der Inhalt erlaubt. Ohne diesen Wunsch dürfte die Leiste dem Terminal den ganzen Platz nehmen.
    let low = heightAnchor.constraint(equalToConstant: 0); low.priority = .fittingSizeLevel
    NSLayoutConstraint.activate([
      low, label.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 12), label.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 8), heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
      edge.leadingAnchor.constraint(equalTo: leadingAnchor), edge.trailingAnchor.constraint(equalTo: trailingAnchor), edge.bottomAnchor.constraint(equalTo: bottomAnchor), edge.heightAnchor.constraint(equalToConstant: 1),
    ] + shapes[.alone]!)
    showsLargeContentViewer = true; addInteraction(UILargeContentViewerInteraction(delegate: self))
  }
  required init?(coder: NSCoder) { fatalError("nur aus dem Code") }

  /// Der PC nennt nur die Maße und nicht, von wem sie sind: Es kann auch ein anderes Handy sein. Darum steht hier kein Name.
  func update(_ words: Words, foreign: Bool, canWork: Bool) {
    hide(!foreign)
    label.font = Look.font(15, .regular, traitCollection, most: Self.most); label.text = words["sizedByOnly"]; largeContentTitle = label.text
    take.rename(words["takeSize"]); take.accessibilityLabel = words["takeSize"]; take.isHidden = !canWork
  }
  /// Nebeneinander nur, solange der Satz mit zwei Zeilen auskommt. Vor dem Anordnen zu rufen.
  func fit(_ width: CGFloat) {
    let all = width - safeAreaInsets.left - safeAreaInsets.right - 24, beside = all + 4 - 12 - take.intrinsicContentSize.width
    let high = label.sizeThatFits(CGSize(width: max(1, beside), height: .greatestFiniteMagnitude)).height
    shape = take.isHidden ? .alone : beside < 120 || high > label.font.lineHeight * 2.5 ? .under : .beside
    label.preferredMaxLayoutWidth = shape == .beside ? beside : all
  }
}
#endif
