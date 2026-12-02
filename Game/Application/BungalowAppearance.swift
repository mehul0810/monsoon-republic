import simd

/// Original gamewear choices for the four independently rendered layers.
struct BungalowAppearance {
  enum Layer: String, CaseIterable {
    case innerTop, innerBottom, outerTop, outerBottom, footwear

    var label: String {
      switch self {
      case .innerTop: "Inner top"
      case .innerBottom: "Inner bottom"
      case .outerTop: "Outer top"
      case .outerBottom: "Outer bottom"
      case .footwear: "Footwear"
      }
    }
  }

  enum Textile: Int {
    case cotton = 64, ribKnit, laceKnit, satin, denim
    case linen = 84, jersey, gingham
  }

  struct Item: Identifiable {
    let id: String
    let name: String
    let layer: Layer
    let textile: Textile
    let color: SIMD3<Float>
    let variant: String?
    let requiresVariant: Bool

    init(id: String, name: String, layer: Layer, textile: Textile, color: SIMD3<Float>,
         variant: String? = nil, requiresVariant: Bool = false) {
      self.id=id; self.name=name; self.layer=layer; self.textile=textile; self.color=color
      self.variant=variant; self.requiresVariant=requiresVariant
    }
  }

  enum Expression: String, CaseIterable {
    case neutral, smile, blink, glance

    var clip: String? {
      switch self {
      case .neutral: nil
      case .smile: "faceSmile"
      case .blink: "faceBlink"
      case .glance: "faceGlance"
      }
    }
  }

  enum Action {
    case toggle(Layer), wear(String), expression(Expression)
  }

  private static let catalog: [Item] = [
    Item(id: "inner-top-cotton", name: "Cotton bralette", layer: .innerTop, textile: .cotton, color: [0.76,0.69,0.63]),
    Item(id: "inner-top-lace", name: "Lace-knit bralette", layer: .innerTop, textile: .laceKnit, color: [0.28,0.19,0.19]),
    Item(id: "inner-top-rib", name: "Rib-knit bralette", layer: .innerTop, textile: .ribKnit, color: [0.43,0.52,0.42]),
    Item(id: "inner-top-jersey", name: "Soft jersey bralette", layer: .innerTop, textile: .jersey, color: [0.45,0.35,0.31]),
    Item(id: "inner-bottom-cotton", name: "Cotton briefs", layer: .innerBottom, textile: .cotton, color: [0.76,0.69,0.63]),
    Item(id: "inner-bottom-lace", name: "Lace-knit briefs", layer: .innerBottom, textile: .laceKnit, color: [0.28,0.19,0.19]),
    Item(id: "inner-bottom-rib", name: "Rib-knit briefs", layer: .innerBottom, textile: .ribKnit, color: [0.43,0.52,0.42]),
    Item(id: "inner-bottom-jersey", name: "Soft jersey briefs", layer: .innerBottom, textile: .jersey, color: [0.45,0.35,0.31]),
    Item(id: "outer-top-cotton", name: "Cotton camisole", layer: .outerTop, textile: .cotton, color: [0.38,0.49,0.36]),
    Item(id: "outer-top-rib", name: "Rib-knit lounge top", layer: .outerTop, textile: .ribKnit, color: [0.68,0.58,0.47]),
    Item(id: "outer-top-satin", name: "Satin lounge top", layer: .outerTop, textile: .satin, color: [0.46,0.34,0.40]),
    Item(id: "outer-top-linen", name: "Linen-blend camisole", layer: .outerTop, textile: .linen, color: [0.73,0.69,0.58]),
    Item(id: "outer-top-waistcoat", name: "Tailored ivory waistcoat", layer: .outerTop, textile: .linen, color: [0.78,0.75,0.66], variant: "waistcoat", requiresVariant: true),
    Item(id: "outer-bottom-satin", name: "Satin lounge shorts", layer: .outerBottom, textile: .satin, color: [0.53,0.39,0.43]),
    Item(id: "outer-bottom-cotton", name: "Cotton lounge shorts", layer: .outerBottom, textile: .cotton, color: [0.60,0.57,0.49]),
    Item(id: "outer-bottom-denim", name: "Denim shorts", layer: .outerBottom, textile: .denim, color: [0.31,0.39,0.48], variant: "denimShorts"),
    Item(id: "outer-bottom-gingham", name: "Gingham lounge shorts", layer: .outerBottom, textile: .gingham, color: [0.45,0.50,0.40]),
    Item(id: "footwear-sneakers", name: "Sneakers", layer: .footwear, textile: .cotton, color: [1,1,1]),
  ]

  private var hidden = Set<Layer>()
  private var selected: [Layer: String] = [:]
  private(set) var expression: Expression = .neutral
  private(set) var expressionStartedAt: Float = 0

  static func items(for layer: Layer) -> [Item] { catalog.filter { $0.layer == layer } }
  static func availableItems(for layer: Layer, variants: Set<String>) -> [Item] {
    items(for:layer).filter { !$0.requiresVariant || $0.variant.map(variants.contains) == true }
  }
  func selectedItem(for layer: Layer) -> Item {
    let options = Self.items(for: layer)
    return options.first { $0.id == selected[layer] } ?? options[0]
  }
  func isVisible(_ layer: Layer) -> Bool { !hidden.contains(layer) }

  /// The caller supplies proximity and posture from the current session.
  @discardableResult mutating func perform(_ action: Action, atWardrobe: Bool, standing: Bool, now: Float = 0) -> Bool {
    guard standing else { return false }
    switch action {
    case .toggle(let layer):
      if hidden.contains(layer) { hidden.remove(layer) } else { hidden.insert(layer) }
    case .wear(let id):
      guard atWardrobe, let item = Self.catalog.first(where: { $0.id == id }) else { return false }
      selected[item.layer] = item.id
      hidden.remove(item.layer)
    case .expression(let value):
      expression = value
      expressionStartedAt = now.isFinite ? now : 0
    }
    return true
  }
}
