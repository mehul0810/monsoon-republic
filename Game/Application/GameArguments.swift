import Darwin
import Foundation

enum GameArguments: Equatable {
    case play(intervalsURL: URL?, plaster: Bool)
    case checkPlaster
    case windowSmoke(intervalsURL: URL?)
    case smoke(outputDirectory: String?)
    case benchmark(width: Int, height: Int)
    case doorwayQA(outputDirectory: String?)
    case cameraMatrix(outputDirectory: String?)
    case materialQA(outputDirectory: String)

    static let usage = "Usage: monsoon-republic [--plaster-frontage [--record-presentation NEW_FILE] | --check-plaster-frontage | --record-presentation NEW_FILE | --window-smoke [--record-presentation NEW_FILE] | --smoke [--output-dir NEW_DIRECTORY] | --benchmark-offscreen WIDTH HEIGHT | --doorway-qa [--output-dir NEW_DIRECTORY] | --camera-matrix [--output-dir NEW_DIRECTORY] | --material-qa --output-dir NEW_DIRECTORY]"

    static func parse(_ args: [String]) throws -> GameArguments {
        switch args {
        case []: return .play(intervalsURL: nil, plaster: false)
        case ["--plaster-frontage"]: return .play(intervalsURL: nil, plaster: true)
        case ["--check-plaster-frontage"]: return .checkPlaster
        case let a where a.count == 3 && a[0] == "--plaster-frontage" && a[1] == "--record-presentation":
            return .play(intervalsURL: try PresentationOutput.validate(a[2]), plaster: true)
        case ["--window-smoke"]: return .windowSmoke(intervalsURL: nil)
        case ["--smoke"]: return .smoke(outputDirectory: nil)
        case ["--doorway-qa"]: return .doorwayQA(outputDirectory: nil)
        case ["--camera-matrix"]: return .cameraMatrix(outputDirectory: nil)
        case let a where a.count == 3 && a[0] == "--material-qa" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .materialQA(outputDirectory: a[2])
        case let a where a.count == 3 && a[0] == "--camera-matrix" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .cameraMatrix(outputDirectory: a[2])
        case let a where a.count == 3 && a[0] == "--doorway-qa" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .doorwayQA(outputDirectory: a[2])
        case let a where a.count == 3 && a[0] == "--benchmark-offscreen":
            guard let width = Int(a[1]), let height = Int(a[2]),
                  (320...3840).contains(width), (200...2160).contains(height) else { throw ArgumentError.usage }
            return .benchmark(width: width, height: height)
        case let a where a.count == 3 && a[0] == "--smoke" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .smoke(outputDirectory: a[2])
        case let a where a.count == 2 && a[0] == "--record-presentation":
            return .play(intervalsURL: try PresentationOutput.validate(a[1]), plaster: false)
        case let a where a.count == 3 && a[0] == "--window-smoke" && a[1] == "--record-presentation":
            return .windowSmoke(intervalsURL: try PresentationOutput.validate(a[2]))
        default: throw ArgumentError.usage
        }
    }
}

enum ArgumentError: LocalizedError {
    case usage
    case invalidOutput(String)

    var errorDescription: String? {
        switch self {
        case .usage: GameArguments.usage
        case .invalidOutput(let reason): "Invalid presentation output: \(reason)"
        }
    }
}

enum PresentationOutput {
    static func validate(_ path: String) throws -> URL {
        guard !path.isEmpty, !path.hasSuffix("/") else {
            throw ArgumentError.invalidOutput("provide a new file path")
        }
        let url = URL(fileURLWithPath: path)
        var isDirectory: ObjCBool = false
        let parent = url.deletingLastPathComponent().path
        guard FileManager.default.fileExists(atPath: parent, isDirectory: &isDirectory), isDirectory.boolValue,
              FileManager.default.isWritableFile(atPath: parent) else {
            throw ArgumentError.invalidOutput("the parent directory must exist and be writable")
        }
        var info = stat()
        let result = url.withUnsafeFileSystemRepresentation { lstat($0!, &info) }
        guard result != 0, errno == ENOENT else {
            throw ArgumentError.invalidOutput("the output path must not already exist")
        }
        return url
    }
}
