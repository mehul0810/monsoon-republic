import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Writes a fixed set of smoke frames into a newly created directory.
struct SmokeFrameExport {
    enum Failure: Error { case imageCreation, pngEncoding }
    let directory: URL

    init(path: String) throws {
        guard !path.isEmpty else { throw CocoaError(.fileWriteInvalidFileName) }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let result = url.withUnsafeFileSystemRepresentation { mkdir($0!, 0o700) }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        directory = url
    }

    func write(_ pixels: [UInt32], width: Int, height: Int, name: String) throws {
        let bytes = pixels.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: bytes as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: colorSpace,
                                  bitmapInfo: CGBitmapInfo.byteOrder32Little.union(
                                      CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)),
                                  provider: provider, decode: nil, shouldInterpolate: false,
                                  intent: .defaultIntent) else { throw Failure.imageCreation }
        let encoded = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(encoded, UTType.png.identifier as CFString, 1, nil)
        else { throw Failure.pngEncoding }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.pngEncoding }
        try (encoded as Data).write(to: directory.appendingPathComponent(name), options: .withoutOverwriting)
    }
}
