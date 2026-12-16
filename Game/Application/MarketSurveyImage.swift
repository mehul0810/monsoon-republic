/// The fixed daytime and rain views include a broad neutral paving strip.
/// A close-up inside the avatar still has thousands of different colours.
/// Test both outer thirds so one bright sliver cannot pass a blocked view.
enum MarketSurveyImage {
  static func showsStreet(_ bgra: [UInt32], width: Int, height: Int) -> Bool {
    guard (48...8192).contains(width), (36...8192).contains(height),
          bgra.count == width*height else { return false }
    let band = width/3
    for start in [0, width-band] {
      var paving = 0
      for y in (height*2/3)..<height {
        for x in start..<(start+band) {
          let pixel = bgra[y*width+x]
          let r = Int(pixel >> 16 & 255), g = Int(pixel >> 8 & 255), b = Int(pixel & 255)
          if min(r,g,b) >= 55 && max(r,g,b) - min(r,g,b) <= 25 { paving += 1 }
        }
      }
      guard paving*100 >= 4*band*(height-height*2/3) else { return false }
    }
    return true
  }
}
