import AppKit

/// Read-only prompts. The play view remains first responder throughout.
@MainActor
final class BungalowKeyHUD: NSStackView {
  struct Row: Equatable {
    let key: String
    let text: String
    var active = false
  }

  private var rows: [Row] = []

  override init(frame: NSRect) {
    super.init(frame:frame)
    orientation = .vertical
    alignment = .leading
    spacing = 6
    isHidden = true
    setAccessibilityRole(.group)
    setAccessibilityLabel("Game controls")
  }

  required init?(coder: NSCoder) { nil }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func show(_ next: [Row]) {
    guard rows != next else { return }
    rows = next
    for row in arrangedSubviews { removeArrangedSubview(row); row.removeFromSuperview() }
    isHidden = next.isEmpty
    for row in next {
      let key = NSTextField(labelWithString:row.key)
      key.font = .monospacedSystemFont(ofSize:11,weight:.bold)
      key.textColor = NSColor(calibratedRed:0.09,green:0.12,blue:0.12,alpha:1)
      key.alignment = .center
      let chip = NSView()
      chip.wantsLayer = true
      chip.layer?.cornerRadius = 4
      chip.layer?.backgroundColor = NSColor(calibratedRed:0.91,green:0.93,blue:0.89,alpha:1).cgColor
      key.translatesAutoresizingMaskIntoConstraints = false
      chip.addSubview(key)
      NSLayoutConstraint.activate([
        key.leadingAnchor.constraint(equalTo:chip.leadingAnchor,constant:6),
        key.trailingAnchor.constraint(equalTo:chip.trailingAnchor,constant:-6),
        key.centerYAnchor.constraint(equalTo:chip.centerYAnchor),
        chip.heightAnchor.constraint(equalToConstant:21),
        chip.widthAnchor.constraint(greaterThanOrEqualToConstant:23)
      ])
      let label = NSTextField(labelWithString:row.text)
      label.font = .systemFont(ofSize:13,weight:row.active ? .bold : .medium)
      label.textColor = .white
      label.lineBreakMode = .byTruncatingTail
      let line = NSStackView(views:[chip,label])
      line.alignment = .centerY
      line.spacing = 9
      addArrangedSubview(line)
    }
  }
}


@MainActor
final class BungalowKeyBackdrop: NSVisualEffectView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
