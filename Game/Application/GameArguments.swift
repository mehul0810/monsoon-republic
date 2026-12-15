import Darwin
import Foundation

enum DistrictFrameStudy { case district, locomotion, hands, varshaRoute }

enum GameArguments: Equatable {
    case play(intervalsURL: URL?)
    case meetIdris
    case fullWorld
    case varsha250m
    case varshaCapture(String, VarshaCaptureMode)
    case bungalowFrames(outputDirectory: String, fullResolution: Bool = false)
    case presentationReplay(intervalsURL: URL, visitDev: Bool = false)
    case windowSmoke(intervalsURL: URL?)
    case smoke(outputDirectory: String?)
    case benchmark(width: Int, height: Int, profileRenderPasses: Bool = false)
    case spatialComparison(outputDirectory: String?)
    case doorwayQA(outputDirectory: String?)
    case cameraMatrix(outputDirectory: String?, trace: Bool, coverage: Bool)
    case regionalSurvey(outputDirectory: String, capturePassMotion: Bool = false)
    case districtFrames(outputDirectory: String, study: DistrictFrameStudy = .district)
    case materialQA(outputDirectory: String)

    static let usage = "Usage: monsoon-republic [--bungalow-frames --output-dir NEW_DIRECTORY | --bungalow-4k --output-dir NEW_DIRECTORY | --full-world | --varsha-quarter-250m [--output-dir NEW_DIRECTORY [--save-replay | --resume-replay SOURCE]] | --meet-idris | --record-presentation NEW_FILE | --replay-presentation-4k NEW_FILE [--visit-dev] | --window-smoke [--record-presentation NEW_FILE] | --smoke [--output-dir NEW_DIRECTORY] | --benchmark-offscreen WIDTH HEIGHT [--profile-render-passes] | --compare-spatial-4k [--output-dir NEW_DIRECTORY] | --doorway-qa [--output-dir NEW_DIRECTORY] | --camera-matrix [--trace | --coverage] [--output-dir NEW_DIRECTORY] | --regional-survey --output-dir NEW_DIRECTORY [--capture-pass-motion] | --district-frames --output-dir NEW_DIRECTORY | --locomotion-frames --output-dir NEW_DIRECTORY | --hand-motion-frames --output-dir NEW_DIRECTORY | --material-qa --output-dir NEW_DIRECTORY]"

    static func parse(_ args: [String]) throws -> GameArguments {
        switch args {
        case []: return .play(intervalsURL: nil)
        case ["--full-world"]: return .fullWorld
        case ["--varsha-quarter-250m"]: return .varsha250m
        case let a where a.count >= 3 && a[0] == "--varsha-quarter-250m" && a[1] == "--output-dir" && !a[2].isEmpty:
            if a.count == 3 { return .varshaCapture(a[2], .ordinary) }
            if a.count == 4 && a[3] == "--save-replay" { return .varshaCapture(a[2], .save) }
            if a.count == 5 && a[3] == "--resume-replay" && !a[4].isEmpty { return .varshaCapture(a[2], .resume(a[4])) }
            throw ArgumentError.usage
        case let a where a.count == 3 && a[0] == "--bungalow-frames" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .bungalowFrames(outputDirectory:a[2])
        case let a where a.count == 3 && a[0] == "--bungalow-4k" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .bungalowFrames(outputDirectory:a[2], fullResolution:true)
        case ["--meet-idris"]: return .meetIdris
        case ["--window-smoke"]: return .windowSmoke(intervalsURL: nil)
        case ["--smoke"]: return .smoke(outputDirectory: nil)
        case ["--compare-spatial-4k"]: return .spatialComparison(outputDirectory: nil)
        case let a where a.count == 3 && a[0] == "--compare-spatial-4k" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .spatialComparison(outputDirectory: a[2])
        case ["--doorway-qa"]: return .doorwayQA(outputDirectory: nil)
        case ["--camera-matrix"]: return .cameraMatrix(outputDirectory: nil, trace: false, coverage: false)
        case ["--camera-matrix", "--trace"]: return .cameraMatrix(outputDirectory: nil, trace: true, coverage: false)
        case ["--camera-matrix", "--coverage"]: return .cameraMatrix(outputDirectory: nil, trace: false, coverage: true)
        case let a where a.count == 3 && a[0] == "--regional-survey" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .regionalSurvey(outputDirectory:a[2])
        case let a where a.count == 4 && a[0] == "--regional-survey" && a[1] == "--output-dir"
            && !a[2].isEmpty && a[3] == "--capture-pass-motion":
            return .regionalSurvey(outputDirectory:a[2], capturePassMotion:true)
        case let a where a.count == 3 && a[0] == "--district-frames" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .districtFrames(outputDirectory: a[2])
        case let a where a.count == 3 && a[0] == "--locomotion-frames" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .districtFrames(outputDirectory: a[2], study: .locomotion)
        case let a where a.count == 3 && a[0] == "--hand-motion-frames" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .districtFrames(outputDirectory: a[2], study: .hands)
        case let a where a.count == 3 && a[0] == "--material-qa" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .materialQA(outputDirectory: a[2])
        case let a where a.count == 3 && a[0] == "--camera-matrix" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .cameraMatrix(outputDirectory: a[2], trace: false, coverage: false)
        case let a where a.count == 4 && a[0] == "--camera-matrix" && a[1] == "--trace" && a[2] == "--output-dir" && !a[3].isEmpty:
            return .cameraMatrix(outputDirectory: a[3], trace: true, coverage: false)
        case let a where a.count == 4 && a[0] == "--camera-matrix" && a[1] == "--coverage" && a[2] == "--output-dir" && !a[3].isEmpty:
            return .cameraMatrix(outputDirectory: a[3], trace: false, coverage: true)
        case let a where a.count == 3 && a[0] == "--doorway-qa" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .doorwayQA(outputDirectory: a[2])
        case let a where a.first == "--benchmark-offscreen" &&
            (a.count == 3 || (a.count == 4 && a[3] == "--profile-render-passes")):
            guard let width = Int(a[1]), let height = Int(a[2]),
                  (320...3840).contains(width), (200...2160).contains(height) else { throw ArgumentError.usage }
            return .benchmark(width: width, height: height, profileRenderPasses: a.count == 4)
        case let a where a.count == 3 && a[0] == "--smoke" && a[1] == "--output-dir" && !a[2].isEmpty:
            return .smoke(outputDirectory: a[2])
        case let a where a.count == 2 && a[0] == "--record-presentation":
            return .play(intervalsURL: try PresentationOutput.validate(a[1]))
        case let a where a.first == "--replay-presentation-4k":
            let visitDev = a.count == 3 && a[2] == "--visit-dev"
            guard (a.count == 2 || visitDev), a[1] != "--visit-dev" else { throw ArgumentError.usage }
            return .presentationReplay(intervalsURL: try PresentationOutput.validate(a[1]), visitDev: visitDev)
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
