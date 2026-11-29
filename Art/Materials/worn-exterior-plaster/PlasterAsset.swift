import AegisCore
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The original private study maps, kept in their authored color spaces.
private final class PlasterBundleMarker: NSObject {}

public enum PlasterAsset {
    public struct Maps {
        public let base: SceneMesh.BaseColor
        public let material: SceneMesh.LinearTexture
    }
    public enum AssetError: LocalizedError {
        case missingBundle
        case missing(String)
        case invalid(String)
        public var errorDescription: String? {
            switch self {
            case .missingBundle: return "missing bundled plaster resources"
            case .missing(let name): return "missing bundled \(name) map"
            case .invalid(let name): return "invalid \(name) map (expected opaque 256×256 RGBA8 PNG in its authored color space)"
            }
        }
    }

    public static func load() throws -> Maps {
        // SwiftPM's generated Bundle.module traps if the whole resource bundle is missing.
        // Find the same locations explicitly so an incomplete install fails with a useful error.
        let roots = [Bundle.main.resourceURL, Bundle(for: PlasterBundleMarker.self).resourceURL, Bundle.main.bundleURL]
        let bundle = roots.compactMap { $0?.appendingPathComponent("MonsoonRepublic_MonsoonPlaster.bundle") }
            .compactMap { Bundle(url: $0) }.first
        guard let bundle else { throw AssetError.missingBundle }
        return try load(baseURL: bundle.url(forResource: "base-color-srgb", withExtension: "png"),
                        materialURL: bundle.url(forResource: "metallic-roughness-linear", withExtension: "png"))
    }

    static func load(baseURL: URL?, materialURL: URL?) throws -> Maps {
        let color = try pixels(baseURL, name: "base color", colorSpace: CGColorSpace.sRGB)
        let data = try pixels(materialURL, name: "metallic-roughness", colorSpace: CGColorSpace.linearSRGB)
        guard stride(from: 0, to: data.count, by: 4).allSatisfy({ data[$0] == 255 && data[$0 + 2] == 0 }),
              let base = SceneMesh.BaseColor(width: 256, height: 256, rgba: color),
              let material = SceneMesh.LinearTexture(width: 256, height: 256, rgba: data) else {
            throw AssetError.invalid("metallic-roughness")
        }
        return Maps(base: base, material: material)
    }

    private static func pixels(_ url: URL?, name: String, colorSpace: CFString) throws -> [UInt8] {
        guard let url, FileManager.default.fileExists(atPath: url.path) else { throw AssetError.missing(name) }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              CGImageSourceGetCount(source) == 1, CGImageSourceGetStatus(source) == .statusComplete,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == 256, image.height == 256, image.bitsPerComponent == 8,
              image.bitsPerPixel == 32, image.bytesPerRow == 1024,
              image.bitmapInfo == CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
              image.colorSpace?.name == colorSpace,
              let bytes = image.dataProvider?.data as Data?, bytes.count == 256 * 256 * 4 else {
            throw AssetError.invalid(name)
        }
        let rgba = [UInt8](bytes)
        guard stride(from: 3, to: rgba.count, by: 4).allSatisfy({ rgba[$0] == 255 }) else {
            throw AssetError.invalid(name)
        }
        return rgba
    }
}
