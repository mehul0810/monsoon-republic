import simd

/// Visual transition for the appearance action already accepted by the session.
/// The logical selection is committed immediately; the old or new mesh remains
/// drawable until its corresponding take-off/put-on phase has finished.
struct BungalowWardrobeDressing {
  let layer: BungalowAppearance.Layer
  let removing: Bool
  let replacing: Bool
  let previousItem: BungalowAppearance.Item
  let takeClip: String
  let putClip: String
  let duration: Float
  private(set) var elapsed: Float = 0

  var complete: Bool { elapsed >= duration * (replacing ? 2 : 1) }
  var removalProgress: Float {
    let phase = min(1,max(0,elapsed / duration - (replacing && elapsed >= duration ? 1 : 0)))
    return replacing ? (elapsed < duration ? phase : 1-phase) : (removing ? phase : 1-phase)
  }
  var playback: (name: String,time: Float) {
    let taking = replacing ? elapsed < duration : removing
    let phase = replacing && !taking ? elapsed-duration : elapsed
    let clip = taking ? takeClip : putClip
    // The shoe fallback reverses the existing lower-body removal clip.
    let seconds = clip == "dressLower" && !taking ? duration - phase : phase
    return (clip,min(duration,max(0,seconds)))
  }
  mutating func advance(_ dt: Float) {
    guard dt.isFinite, dt > 0, dt <= 0.1 else { return }
    elapsed = min(duration * (replacing ? 2 : 1),elapsed+dt)
  }

  static var clipIDs: Set<String> {
    Set(BungalowAppearance.Layer.allCases.flatMap { layer in
      let pair = clips(for:layer)
      return [pair.take,pair.put]
    })
  }

  static func clips(for layer: BungalowAppearance.Layer) -> (take: String, put: String, duration: Float) {
    switch layer {
    case .innerTop: ("takeInnerTop","putInnerTop",4.5)
    case .outerTop: ("takeOuterTop","putOuterTop",4.5)
    case .innerBottom: ("takeInnerBottom","putInnerBottom",3.5)
    case .outerBottom: ("takeOuterBottom","putOuterBottom",3.5)
    case .footwear: ("dressLower","dressLower",2.4)
    }
  }
}

extension QuarterSession {
  /// Apply the requested selection and, where the private pack supplies both
  /// poses, interpolate the appropriate visible garment in the same session.
  @discardableResult mutating func changeWardrobe(_ action: BungalowAppearance.Action,
                                                  supportedClips: Set<String>) -> Bool {
    let layer: BungalowAppearance.Layer
    switch action {
    case .toggle(let value): layer = value
    case .wear(let id):
      guard let item = BungalowAppearance.Layer.allCases.flatMap({ BungalowAppearance.items(for:$0) }).first(where: { $0.id == id }) else { return false }
      layer = item.layer
    case .expression: return false
    }
    let wasVisible = homeAppearance.isVisible(layer)
    let oldItem = homeAppearance.selectedItem(for:layer)
    let oldID = oldItem.id
    guard homeAppearance.perform(action,atWardrobe:atDressingRail,standing:canStyleAtHome) else { return false }
    let nowVisible = homeAppearance.isVisible(layer)
    let changedItem = oldID != homeAppearance.selectedItem(for:layer).id
    let replacing = wasVisible && nowVisible && changedItem
    let clips = BungalowWardrobeDressing.clips(for:layer)
    if (wasVisible != nowVisible || replacing), supportedClips.contains(clips.take), supportedClips.contains(clips.put) {
      wardrobeDressing = BungalowWardrobeDressing(layer:layer,removing:!nowVisible,replacing:replacing,
                                                  previousItem:oldItem,takeClip:clips.take,putClip:clips.put,duration:clips.duration)
    } else { wardrobeDressing = nil }
    return true
  }

  func wardrobeGarmentProgress(_ layer: BungalowAppearance.Layer) -> Float {
    wardrobeDressing?.layer == layer ? wardrobeDressing!.removalProgress : 0
  }
}
