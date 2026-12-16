// Offline authoring tool for the eight boards along the south arcade.
// Draw lettering locally with macOS fonts. No font files ship with the game.
import CoreGraphics
import CoreText
import Foundation

let names = ["HARBOUR TEA", "RICE MERCHANTS", "SILK", "BOOKS", "ICE HOUSE",
             "COASTAL CAKES", "MARKET STORES", "HILL TEA"]
let paints = [0x115349,0x892f19,0x3b1a26,0x143e4e,0x18677c,0x8a392c,0x234636,0x68472b]
let fonts = ["Georgia-Bold", "AvenirNextCondensed-Bold", "Baskerville-Bold", "Georgia-Bold",
             "AvenirNextCondensed-DemiBold", "Baskerville-Bold", "AvenirNextCondensed-Bold", "Georgia-Bold"]

func colour(_ value: Int) -> CGColor {
  let r = CGFloat(value >> 16)/255
  let g = CGFloat((value >> 8) & 255)/255
  let b = CGFloat(value & 255)/255
  return CGColor(red:r,green:g,blue:b,alpha:1)
}

let width = 1024, row = 128
var bytes = Data(count:width*width*4)
bytes.withUnsafeMutableBytes { ptr in
  let c = CGContext(data:ptr.baseAddress,width:width,height:width,bitsPerComponent:8,
                    bytesPerRow:width*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,
                    bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
  for i in names.indices {
    c.saveGState()
    c.translateBy(x:0,y:CGFloat(width-(i+1)*row))
    c.setFillColor(colour(paints[i]))
    c.fill(CGRect(x:0,y:0,width:width,height:row))
    let ink = i == 2 ? 0xfbd687 : i == 4 ? 0xe2f0eb : 0xfbe1ac
    let gold = colour(i == 4 ? 0xb1cdd4 : 0xd09a51)
    c.setStrokeColor(gold)
    c.setLineWidth(2.4)
    c.stroke(CGRect(x:9,y:8,width:1006,height:112))
    c.setLineWidth(1)
    c.stroke(CGRect(x:14,y:12,width:996,height:104))

    let attrs: [NSAttributedString.Key:Any] = [
      NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(fonts[i] as CFString,92,nil),
      NSAttributedString.Key(kCTKernAttributeName as String): 5,
      NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
    ]
    let letters = CTLineCreateWithAttributedString(NSAttributedString(string:names[i],attributes:attrs))
    let size = CTLineGetBoundsWithOptions(letters,[.useGlyphPathBounds])
    let desired: CGFloat = i == 2 ? 238 : i == 3 ? 486 : 708
    let half = desired/2 + 29
    for side: CGFloat in [-1,1] {
      let x = 512+side*half, end = i == 2 ? 512+side*169 : 512+side*470
      c.setStrokeColor(gold)
      c.setLineWidth(2)
      c.move(to:CGPoint(x:x,y:64))
      c.addLine(to:CGPoint(x:end,y:64))
      c.strokePath()
      c.saveGState()
      c.translateBy(x:x,y:64)
      c.rotate(by:.pi/4)
      c.setFillColor(colour(ink))
      c.fill(CGRect(x:-7,y:-7,width:14,height:14))
      c.restoreGState()
    }
    c.translateBy(x:512,y:64)
    c.scaleBy(x:desired/size.width,y:76/size.height)
    for (dx,dy,cost) in [(2,-3,0x180e09),(0,0,ink)] {
      c.textPosition=CGPoint(x:CGFloat(dx)-size.midX,y:CGFloat(dy)-size.midY)
      c.setFillColor(colour(cost))
      CTLineDraw(letters,c)
    }
    c.restoreGState()
  }
}
guard CommandLine.arguments.count == 2, CommandLine.arguments[1].hasSuffix(".rgba") else {
  fatalError("Supply the output .rgba file")
}
try bytes.write(to:URL(fileURLWithPath:CommandLine.arguments[1]),options:.atomic)
