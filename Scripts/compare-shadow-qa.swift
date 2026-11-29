import CoreGraphics
import Foundation
import ImageIO

struct Image {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init(path: String, width: Int, height: Int) throws {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == width, image.height == height,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw Failure.invalidImage(path, width, height)
        }
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let ok = data.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                            | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { throw Failure.invalidImage(path, width, height) }
        self.width = width
        self.height = height
        self.bytes = data
    }

    init(width: Int, height: Int, bytes: [UInt8]) {
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    func value(_ x: Int, _ y: Int) -> Double {
        let i = (y * width + x) * 4
        return 0.2126 * Double(bytes[i]) + 0.7152 * Double(bytes[i + 1]) + 0.0722 * Double(bytes[i + 2])
    }
}

enum Failure: Error, LocalizedError {
    case usage
    case invalidImage(String, Int, Int)
    case selfTest
    var errorDescription: String? {
        switch self {
        case .usage: return "Usage: swift Scripts/compare-shadow-qa.swift UNSHADOWED_CAR SHADOWED_CAR UNSHADOWED_DOOR SHADOWED_DOOR | --self-test"
        case .selfTest: return "Shadow comparison self-test failed"
        case let .invalidImage(path, width, height): return "Cannot read \(width)×\(height) image: \(path)"
        }
    }
}

func average(_ image: Image, x: Range<Int>, y: Range<Int>) -> Double {
    var sum = 0.0
    for row in y { for column in x { sum += image.value(column, row) } }
    return sum / Double(x.count * y.count)
}

struct EdgeResult {
    let rows: Int
    let widthMean: Double
    let maxStep: Int
    let longestPlateau: Int
}

func edge(reference: Image, shadow: Image) -> EdgeResult {
    // The left edge of the doorway cast shadow, kept away from the door and awning.
    let rows = 85..<190, search = 110..<184
    var widths: [Int] = [], positions: [(Int, Int)] = []
    func delta(_ x: Int, _ y: Int) -> Double { reference.value(x, y) - shadow.value(x, y) }
    for y in rows {
        let outside = (110..<115).reduce(0.0) { $0 + delta($1, y) } / 5
        let inside = (176..<183).reduce(0.0) { $0 + delta($1, y) } / 7
        let span = inside - outside
        guard span >= 8 else { continue }
        let low = outside + span * 0.1, mid = outside + span * 0.5, high = outside + span * 0.9
        guard let x10 = search.first(where: { delta($0, y) >= low }),
              let x50 = search.first(where: { delta($0, y) >= mid }),
              let x90 = search.first(where: { delta($0, y) >= high }),
              x10 <= x50, x50 <= x90 else { continue }
        widths.append(x90 - x10)
        positions.append((y, x50))
    }
    var maxStep = 0, longest = 0, plateau = 0
    var previous: (Int, Int)?
    for position in positions {
        if let previous, position.0 == previous.0 + 1 {
            maxStep = max(maxStep, abs(position.1 - previous.1))
            plateau = position.1 == previous.1 ? plateau + 1 : 1
        } else { plateau = 1 }
        longest = max(longest, plateau)
        previous = position
    }
    return EdgeResult(rows: positions.count,
                      widthMean: widths.isEmpty ? 0 : Double(widths.reduce(0,+)) / Double(widths.count),
                      maxStep: maxStep, longestPlateau: longest)
}

func selfTest() throws {
    let width = 512, height = 288
    func fixture(soft: Bool, shadow: Bool) -> Image {
        var data = [UInt8](repeating: 255, count: width * height * 4)
        for y in 85..<190 {
            let boundary = 145 - (y - 85) / 5
            for x in 110..<184 {
                let amount = !shadow ? 0 : (soft ? max(0, min(4, x - boundary + 1)) * 20 : (x >= boundary ? 80 : 0))
                let value = UInt8(200 - amount), i = (y * width + x) * 4
                data[i] = value; data[i + 1] = value; data[i + 2] = value
            }
        }
        return Image(width: width, height: height, bytes: data)
    }
    let reference = fixture(soft: false, shadow: false)
    let hard = edge(reference: reference, shadow: fixture(soft: false, shadow: true))
    let soft = edge(reference: reference, shadow: fixture(soft: true, shadow: true))
    let none = edge(reference: reference, shadow: reference)
    guard hard.rows == 105, hard.widthMean == 0, hard.maxStep == 1,
          hard.longestPlateau == 5, soft.rows == 105, soft.widthMean > hard.widthMean,
          none.rows == 0 else { throw Failure.selfTest }
    // Check the actual PNG decoder's top-left orientation, not just array arithmetic.
    let marker: [UInt8] = [255, 0, 0, 255, 0, 255, 0, 255,
                           0, 0, 255, 255, 255, 255, 255, 255]
    guard let provider = CGDataProvider(data: Data(marker) as CFData),
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let image = CGImage(width: 2, height: 2, bitsPerComponent: 8, bitsPerPixel: 32,
                              bytesPerRow: 8, space: space,
                              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                                .union(.byteOrder32Big), provider: provider, decode: nil,
                              shouldInterpolate: false, intent: .defaultIntent) else { throw Failure.selfTest }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("shadow-qa-\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: url) }
    guard let output = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        throw Failure.selfTest
    }
    CGImageDestinationAddImage(output, image, nil)
    guard CGImageDestinationFinalize(output) else { throw Failure.selfTest }
    let decoded = try Image(path: url.path, width: 2, height: 2)
    guard abs(decoded.value(0, 0) - 0.2126 * 255) < 0.01,
          abs(decoded.value(0, 1) - 0.0722 * 255) < 0.01 else { throw Failure.selfTest }
    print("Shadow comparison self-test passed: absent, hard and softened edges; PNG orientation.")
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    if args == ["--self-test"] {
        try selfTest()
        exit(0)
    }
    guard args.count == 4 else { throw Failure.usage }
    let carRef = try Image(path: args[0], width: 1024, height: 576)
    let carShadow = try Image(path: args[1], width: 1024, height: 576)
    let doorRef = try Image(path: args[2], width: 512, height: 288)
    let doorShadow = try Image(path: args[3], width: 512, height: 288)
    let roadRef = average(carRef, x: 300..<360, y: 470..<495)
    let roadOn = average(carShadow, x: 300..<360, y: 470..<495)
    let litRef = average(doorRef, x: 100..<115, y: 125..<160)
    let shadeRef = average(doorRef, x: 155..<175, y: 125..<160)
    let litOn = average(doorShadow, x: 100..<115, y: 125..<160)
    let shadeOn = average(doorShadow, x: 155..<175, y: 125..<160)
    func contrast(_ lit: Double, _ shade: Double) -> String {
        lit > 0 ? String(format: "%.3f", (lit - shade) / lit) : "undefined (black lit region)"
    }
    let result = edge(reference: doorRef, shadow: doorShadow)
    print(String(format: "Road near tire, mean sRGB luma: %.2f -> %.2f (darkening %.2f / 255)", roadRef, roadOn, roadRef - roadOn))
    print(String(format: "Door wall: lit %.2f -> %.2f, shadow %.2f -> %.2f", litRef, litOn, shadeRef, shadeOn)
          + "; contrast \(contrast(litRef, shadeRef)) -> \(contrast(litOn, shadeOn))")
    if result.rows == 0 { print("Door cast edge: none detected in the region (0/105 rows); edge metrics unavailable.") }
    else { print(String(format: "Door cast edge: %d/105 rows detected; mean 10–90%% width %.2f px; max row step %d px; longest vertical plateau %d rows", result.rows, result.widthMean, result.maxStep, result.longestPlateau)) }
    print("Diagnostic only: compare matched, visually aligned images; these are image-space proxies, not physical shadow or presentation measurements.")
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
