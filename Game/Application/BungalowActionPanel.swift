import AegisCore
import AppKit
import MonsoonWorld
import simd

enum BungalowHUDTab: Int { case activities, wardrobe, face }

enum BungalowHUDChoice: Equatable {
  case routine(HomeAction)
  case fixture(BungalowActivities.Fixture)
  case door(BungalowDoors.Room)
  case toggle(BungalowAppearance.Layer)
  case wear(String)
  case expression(BungalowAppearance.Expression)
}

struct BungalowHUDRow: Equatable {
  let choice: BungalowHUDChoice
  let title: String
  let detail: String
  let enabled: Bool
}

extension QuarterSession {
  var canStyleAtHome: Bool {
    KavyaBungalow.isLayout(layout) && activeHomeAction == nil &&
      homePerformance.clip == .idle && !scene.driving && jumpHeight == 0 && crouch < 0.05 && squat < 0.05 && !input.crouch && !input.squat
  }

  var atDressingRail: Bool {
    BungalowActivities.candidate(player:scene.player.position,yaw:yaw,doors:bungalowDoors) == .wardrobe
  }

  func hudRows(_ tab: BungalowHUDTab, wardrobe: Bool,
               expressions: Set<BungalowAppearance.Expression>, clips: Set<String>? = nil,
               footwear: Bool = false) -> [BungalowHUDRow] {
    guard KavyaBungalow.isLayout(layout) else { return [] }
    switch tab {
    case .activities:
      var rows: [BungalowHUDRow] = []
      if activeHomeAction == nil {
        switch interaction {
        case .bungalowFixture(let fixture, let action):
          rows.append(.init(choice:.fixture(fixture),title:action,detail:"In reach",enabled:true))
        case .bungalowDoor(let room, let opening):
          rows.append(.init(choice:.door(room),title:"\(opening ? "Open" : "Close") \(room.name) door",detail:"In reach",enabled:true))
        default: break
        }
      }
      let routines = homeActions.map { option -> BungalowHUDRow in
        let place: String
        switch option.id {
        case .sitSofa: place = "Living room · sofa"
        case .sitSofaRelaxed: place = "Living room · sofa corner"
        case .sleepBed, .sitBed: place = "Bedroom · bedside"
        case .washDishes: place = "Kitchen · sink"
        case .cookFood: place = "Kitchen · cooktop"
        case .eatFood: place = "Kitchen · cook a meal first"
        case .useToilet: place = "En-suite · toilet"
        case .shower: place = "En-suite · shower"
        case .swim: place = "Backyard · west pool edge"
        case .exit: place = "Current activity"
        }
        let available = option.id.clip.map { clips?.contains($0.rawValue) ?? true } ?? true
        return .init(choice:.routine(option.id),title:option.title,detail:available ? place : "Animation pack required",enabled:option.enabled && available)
      }
      return rows + routines.filter(\.enabled) + routines.filter { !$0.enabled }
    case .wardrobe:
      let enabled = wardrobe && canStyleAtHome
      return BungalowAppearance.Layer.allCases.flatMap { layer -> [BungalowHUDRow] in
        let layerEnabled = enabled && (layer != .footwear || footwear)
        let current = homeAppearance.selectedItem(for:layer)
        let worn = homeAppearance.isVisible(layer)
        let toggle = BungalowHUDRow(choice:.toggle(layer),title:"\(worn ? "Remove" : "Put on") \(current.name.lowercased())",
          detail:layer.label,enabled:layerEnabled)
        return [toggle] + BungalowAppearance.items(for:layer).map { item in
          let selected = worn && item.id == current.id
          return .init(choice:.wear(item.id),title:item.name,detail:selected ? "\(layer.label) · Wearing" : layer.label,
                       enabled:layerEnabled && atDressingRail && !selected)
        }
      }
    case .face:
      return BungalowAppearance.Expression.allCases.map { expression in
        let label = expression.rawValue.capitalized
        return .init(choice:.expression(expression),title:label,
                     detail:expression == homeAppearance.expression ? "Selected" : "Facial expression",
                     enabled:canStyleAtHome && expressions.contains(expression))
      }
    }
  }

  /// A stale menu row may refer to a finished meal or a door the player has left.
  /// Check the same live options again immediately before dispatch.
  @discardableResult mutating func activateHUD(_ choice: BungalowHUDChoice, tab: BungalowHUDTab,
      wardrobe: Bool, expressions: Set<BungalowAppearance.Expression>, clips: Set<String>? = nil,
      footwear: Bool = false) -> Bool {
    guard hudRows(tab,wardrobe:wardrobe,expressions:expressions,clips:clips,footwear:footwear).contains(where: { $0.choice == choice && $0.enabled })
    else { return false }
    switch choice {
    case .routine(let action): performHomeAction(action)
    case .fixture, .door: interact()
    case .toggle(let layer):
      return homeAppearance.perform(.toggle(layer),atWardrobe:atDressingRail,standing:canStyleAtHome)
    case .wear(let id):
      return homeAppearance.perform(.wear(id),atWardrobe:atDressingRail,standing:canStyleAtHome)
    case .expression(let expression):
      return homeAppearance.perform(.expression(expression),atWardrobe:false,standing:canStyleAtHome,now:time)
    }
    return true
  }
}

@MainActor
private final class HomeActionTable: NSTableView {
  var confirm: (() -> Void)?
  var shortcut: ((NSEvent) -> Bool)?
  override func keyDown(with event: NSEvent) {
    if shortcut?(event) == true { return }
    if [36,76,49].contains(event.keyCode) {
      if !event.isARepeat { confirm?() }
      return
    }
    super.keyDown(with:event)
  }
}

@MainActor
final class BungalowActionPanel: NSVisualEffectView, NSTableViewDataSource, NSTableViewDelegate {
  private let tabs = NSSegmentedControl(labels:["Activities","Wardrobe","Face"],trackingMode:.selectOne,target:nil,action:nil)
  private let caption = NSTextField(wrappingLabelWithString:"")
  private let table = HomeActionTable()
  private var rows: [BungalowHUDRow] = []
  private(set) var tab: BungalowHUDTab = .activities
  var select: ((BungalowHUDChoice) -> Void)?
  var tabChanged: (() -> Void)?
  var close: (() -> Void)?

  init() {
    super.init(frame:.zero)
    appearance = NSAppearance(named:.darkAqua)
    material = .hudWindow
    blendingMode = .withinWindow
    state = .active
    wantsLayer = true
    layer?.cornerRadius = 12
    let heading = NSTextField(labelWithString:"Actions")
    heading.font = .systemFont(ofSize:19,weight:.semibold)
    let done = NSButton(title:"Done",target:self,action:#selector(dismiss))
    done.keyEquivalent = "\u{1b}"
    done.setAccessibilityLabel("Close actions")
    let top = NSStackView(views:[heading,NSView(),done])
    tabs.selectedSegment = tab.rawValue
    tabs.target = self
    tabs.action = #selector(changeTab)
    tabs.segmentDistribution = .fillEqually
    tabs.setAccessibilityLabel("Action category")
    tabs.toolTip = "1 Activities · 2 Wardrobe · 3 Face"
    caption.font = .systemFont(ofSize:12)
    caption.textColor = .secondaryLabelColor
    caption.maximumNumberOfLines = 2
    let col = NSTableColumn(identifier:.init("homeAction"))
    col.resizingMask = .autoresizingMask
    table.addTableColumn(col)
    table.headerView = nil
    table.focusRingType = .default
    table.backgroundColor = .clear
    table.rowHeight = 44
    table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    table.intercellSpacing = .init(width:0,height:1)
    table.dataSource = self
    table.delegate = self
    table.target = self
    table.action = #selector(clickRow)
    table.setAccessibilityLabel("Available game actions")
    table.shortcut = { [weak self] event in self?.handleShortcut(event) ?? false }
    table.confirm = { [weak self] in guard let self else { return }; perform(row:table.selectedRow) }
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.documentView = table
    let stack = NSStackView(views:[top,tabs,caption,scroll])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo:topAnchor,constant:12),stack.bottomAnchor.constraint(equalTo:bottomAnchor,constant:-10),
      stack.leadingAnchor.constraint(equalTo:leadingAnchor,constant:12),stack.trailingAnchor.constraint(equalTo:trailingAnchor,constant:-12)
    ] + [top,tabs,caption,scroll].map { $0.widthAnchor.constraint(equalTo:stack.widthAnchor) })
  }
  required init?(coder:NSCoder) { nil }

  func refresh(_ next: [BungalowHUDRow], caption text: String) {
    if caption.stringValue != text { caption.stringValue = text }
    guard rows != next else { return }
    let remembered = rows.indices.contains(table.selectedRow) ? rows[table.selectedRow].choice : nil
    rows = next
    table.reloadData()
    if let index = rows.firstIndex(where:{ $0.choice == remembered && $0.enabled }) ?? rows.firstIndex(where: \.enabled) {
      table.selectRowIndexes(IndexSet(integer:index),byExtendingSelection:false)
    }
  }
  func focusList() { window?.makeFirstResponder(table) }
  func numberOfRows(in tableView:NSTableView) -> Int { rows.count }
  func tableView(_ tableView:NSTableView, shouldSelectRow row:Int) -> Bool { rows.indices.contains(row) && rows[row].enabled }
  func tableView(_ tableView:NSTableView, viewFor tableColumn:NSTableColumn?, row:Int) -> NSView? {
    let item = rows[row]
    let cell = NSTableCellView()
    let title = NSTextField(labelWithString:item.title), detail = NSTextField(labelWithString:item.detail)
    title.font = .systemFont(ofSize:13,weight:.medium)
    title.textColor = item.enabled ? .labelColor : .secondaryLabelColor
    detail.font = .systemFont(ofSize:11)
    detail.textColor = .secondaryLabelColor
    let stack = NSStackView(views:[title,detail])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 1
    stack.translatesAutoresizingMaskIntoConstraints = false
    cell.addSubview(stack)
    NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo:cell.leadingAnchor,constant:7),
      stack.centerYAnchor.constraint(equalTo:cell.centerYAnchor),stack.trailingAnchor.constraint(lessThanOrEqualTo:cell.trailingAnchor,constant:-4)])
    cell.textField = title
    cell.setAccessibilityLabel(item.title + ", " + item.detail)
    cell.setAccessibilityEnabled(item.enabled)
    return cell
  }
  @objc private func dismiss() { close?() }
  @objc private func changeTab() {
    tab = BungalowHUDTab(rawValue:tabs.selectedSegment) ?? .activities
    tabChanged?()
    if !rows.isEmpty { table.scrollRowToVisible(0) }
    focusList()
  }
  @objc private func clickRow() { perform(row:table.clickedRow) }
  private func perform(row:Int) {
    guard rows.indices.contains(row), rows[row].enabled else { return }
    select?(rows[row].choice)
  }
  private func handleShortcut(_ event:NSEvent) -> Bool {
    guard event.modifierFlags.intersection([.command,.option,.control]).isEmpty else { return false }
    switch event.keyCode {
    case 4, 53:
      if !event.isARepeat { close?() }
    case 18, 19, 20:
      if !event.isARepeat {
        tabs.selectedSegment = Int(event.keyCode) - 18
        changeTab()
      }
    default: return false
    }
    return true
  }
  override func performKeyEquivalent(with event:NSEvent) -> Bool {
    handleShortcut(event) || super.performKeyEquivalent(with:event)
  }
}
