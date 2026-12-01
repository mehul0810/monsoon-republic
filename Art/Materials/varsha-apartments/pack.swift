import CoreGraphics
import CryptoKit
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Two official, tonemapped 8192×4096 panoramas, decoded to sRGB. 4×4 samples
// per cube texel, averaged in linear light, then encoded to sRGB RGBA8.
struct Source {
  let path: String
  let sha256: String
  let center: Double
}
let sources = [
  Source(
    path: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "",
    sha256: "14fb89bdaadfcc3f3974d1bad29656db0354bf7d96d72f69bc137d991d2fa119", center: 0.13),
  Source(
    path: CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "",
    sha256: "6c7a6f1e9aab94d7810e142dfbcb2eaf73aa57861462b41e743a184c4f6fd5d3", center: 0.88),
]
guard CommandLine.arguments.count == 5 else {
  fatalError("usage: swift pack.swift lounge.jpg room.jpg output.rgba contact-sheet.png")
}
// Open without following a final-component symlink or blocking on a FIFO.
// Check the descriptor before allocating data, then read at most the cap + 1.
struct FileIdentity: Equatable {
  let device: dev_t
  let inode: ino_t
}
func readSource(_ source: Source) throws -> (Data, FileIdentity) {
  let fd = open(source.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
  guard fd >= 0 else { fatalError("cannot open source: \(source.path)") }
  defer { close(fd) }
  var info = stat()
  let cap = 6_000_000
  guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
    info.st_size > 0, info.st_size <= cap
  else { fatalError("source must be a regular file of at most 6 MB: \(source.path)") }
  var result = Data()
  var chunk = [UInt8](repeating: 0, count: 64 * 1024)
  while result.count <= cap {
    let amount = min(chunk.count, cap + 1 - result.count)
    let count = read(fd, &chunk, amount)
    if count < 0 {
      if errno == EINTR { continue }
      fatalError("could not read source: \(source.path)")
    }
    if count == 0 { break }
    result.append(contentsOf: chunk.prefix(count))
  }
  guard result.count <= cap,
    SHA256.hash(data: result).map({ String(format: "%02x", $0) }).joined() == source.sha256
  else { fatalError("source size or SHA-256 does not match: \(source.path)") }
  return (result, FileIdentity(device: info.st_dev, inode: info.st_ino))
}
let inputs = try sources.map { try readSource($0) }
let outputs = Array(CommandLine.arguments[3...4])
let canonicalInputs = sources.map {
  URL(fileURLWithPath: $0.path).standardizedFileURL.resolvingSymlinksInPath().path
}
let canonicalOutputs = outputs.map {
  URL(fileURLWithPath: $0).standardizedFileURL.resolvingSymlinksInPath().path
}
guard canonicalOutputs[0] != canonicalOutputs[1],
  canonicalOutputs.allSatisfy({ !canonicalInputs.contains($0) })
else { fatalError("outputs must be distinct from inputs and each other") }
var outputIdentities: [FileIdentity] = []
for path in outputs {
  var info = stat()
  if stat(path, &info) == 0 {
    let id = FileIdentity(device: info.st_dev, inode: info.st_ino)
    guard !inputs.contains(where: { $0.1 == id }), !outputIdentities.contains(id) else {
      fatalError("output aliases an input or another output")
    }
    outputIdentities.append(id)
  } else if errno != ENOENT {
    fatalError("cannot inspect output path: \(path)")
  }
}
let side = 256
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
func srgb(_ x: Double) -> Double { x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055 }
func direction(_ face: Int, _ s: Double, _ t: Double) -> (Double, Double, Double) {
  switch face {
  case 0: return (1, -t, -s)
  case 1: return (-1, -t, s)
  case 2: return (s, 1, t)
  case 3: return (s, -1, -t)
  case 4: return (s, -t, 1)
  default: return (-s, -t, -1)
  }
}
var output = [UInt8]()
output.reserveCapacity(2 * 6 * side * side * 4)
for (index, source) in sources.enumerated() {
  let data = inputs[index].0
  guard let input = CGImageSourceCreateWithData(data as CFData, nil),
    let properties = CGImageSourceCopyPropertiesAtIndex(input, 0, nil) as? [CFString: Any],
    properties[kCGImagePropertyPixelWidth] as? Int == 8192,
    properties[kCGImagePropertyPixelHeight] as? Int == 4096,
    let image = CGImageSourceCreateThumbnailAtIndex(
      input, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: 4096,
        kCGImageSourceCreateThumbnailWithTransform: false,
      ] as CFDictionary), image.width == 4096, image.height == 2048
  else { fatalError("source hash, size or dimensions do not match official input: \(source.path)") }
  let width = image.width
  let height = image.height
  var pixels = [UInt8](repeating: 0, count: width * height * 4)
  pixels.withUnsafeMutableBytes { bytes in
    let context = CGContext(
      data: bytes.baseAddress, width: width, height: height,
      bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: bitmapInfo)!
    // The bitmap context receives the decoded image with its top row first.
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
  }
  let lut = (0...255).map { linear(Double($0) / 255) }
  for face in 0..<6 {
    for y in 0..<side {
      for x in 0..<side {
        var sum = [Double](repeating: 0, count: 3)
        for sy in 0..<4 {
          for sx in 0..<4 {
            let s = 2 * (Double(x) + (Double(sx) + 0.5) / 4) / Double(side) - 1
            let t = 2 * (Double(y) + (Double(sy) + 0.5) / 4) / Double(side) - 1
            let (dx, dy, dz) = direction(face, s, t)
            let u = source.center + atan2(dx, dz) / (2 * Double.pi)
            let v = acos(max(-1, min(1, dy / sqrt(dx * dx + dy * dy + dz * dz)))) / Double.pi
            let px = (Int(floor((u - floor(u)) * Double(width))) + width) % width
            let py = min(height - 1, max(0, Int(v * Double(height))))
            let offset = (py * width + px) * 4
            for c in 0..<3 { sum[c] += lut[Int(pixels[offset + c])] }
          }
        }
        for c in 0..<3 {
          output.append(UInt8(max(0, min(255, (srgb(sum[c] / 16) * 255).rounded()))))
        }
        output.append(255)
      }
    }
  }
}
try Data(output).write(to: URL(fileURLWithPath: CommandLine.arguments[3]), options: .atomic)
// Inspection sheet: each room is a row, faces in Metal order left to right.
let sheetWidth = side * 6
let sheetHeight = side * 2
var sheet = [UInt8](repeating: 255, count: sheetWidth * sheetHeight * 4)
for room in 0..<2 {
  for face in 0..<6 {
    for y in 0..<side {
      let src = ((room * 6 + face) * side * side + y * side) * 4
      let dst = ((room * side + y) * sheetWidth + face * side) * 4
      sheet.replaceSubrange(dst..<(dst + side * 4), with: output[src..<(src + side * 4)])
    }
  }
}
let provider = CGDataProvider(data: Data(sheet) as CFData)!
let sheetImage = CGImage(
  width: sheetWidth, height: sheetHeight, bitsPerComponent: 8,
  bitsPerPixel: 32, bytesPerRow: sheetWidth * 4, space: space,
  bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
let destination = CGImageDestinationCreateWithURL(
  URL(fileURLWithPath: CommandLine.arguments[4]) as CFURL, UTType.png.identifier as CFString, 1, nil
)!
CGImageDestinationAddImage(destination, sheetImage, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("contact sheet failed") }
print("wrote \(output.count) bytes")
