import AegisPlatform
import AegisMetal
import Foundation
import MonsoonWorld
import MonsoonMissions
import MonsoonAssets

let cameraContinuity = try MonsoonCamera.continuity()
let cameraStatusChanged: @MainActor (StreetCameraStatus) -> Void = { status in
    print("Camera status: \(status)")
}
let arguments: GameArguments
do {
    arguments = try GameArguments.parse(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(2)
}
let isQuarter: Bool
switch arguments {
case .play, .benchmark, .districtFrames, .windowSmoke: isQuarter = true
default: isQuarter = false
}
let layout = try isQuarter ? DistrictLayout.loadQuarter() : DistrictLayout.loadBootstrap()
let pointLight = DistrictLayout.bootstrapPointLight(in: layout)
let awning = try DistrictDecoration.roomAwning()
let cameraOccluders = try DistrictDecoration.roomAwningCameraOccluders(for: awning)
let decoration = try isQuarter ? DistrictDecoration.quarterArt() : DistrictDecoration.routeDecoration()
let appearance = try isQuarter ? QuarterAppearance() : nil
switch arguments {
case .districtFrames(let path):
    do {
        guard let appearance else { throw QuarterAppearance.Failure.invalidMaterial }
        let renderer = try appearance.renderer(layout: layout, art: decoration, light: pointLight,
                                               occluders: cameraOccluders, continuity: cameraContinuity)
        try MaterialQA.captureQuarter(layout: layout, renderer: renderer, export: SmokeFrameExport(path: path))
    } catch {
        FileHandle.standardError.write(Data("District capture failed: \(error)\n".utf8))
        exit(1)
    }
case .materialQA(let outputDirectory):
    do {
        let export = try SmokeFrameExport(path: outputDirectory)
        try MaterialQA.run(layout: layout, decoration: decoration, pointLight: pointLight,
                           cameraOccluders: cameraOccluders, export: export)
    } catch {
        FileHandle.standardError.write(Data("Material QA failed: \(error)\n".utf8))
        exit(1)
    }
case .cameraMatrix(let outputDirectory, let trace, let coverage):
    do {
        let export = try outputDirectory.map { try SmokeFrameExport(path: $0) }
        try CameraMatrixQA.run(layout: layout, decoration: decoration, pointLight: pointLight,
                               cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity, export: export, trace: trace, coverage: coverage)
    } catch {
        FileHandle.standardError.write(Data("Camera matrix failed: \(error)\n".utf8))
        exit(1)
    }
case .doorwayQA(let outputDirectory):
    do {
        let export = try outputDirectory.map { try SmokeFrameExport(path: $0) }
        try DoorwayQA.run(layout: layout, decoration: decoration, pointLight: pointLight,
                          cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity, export: export)
    } catch {
        FileHandle.standardError.write(Data("Doorway QA failed: \(error)\n".utf8))
        exit(1)
    }
case .benchmark(let width, let height):
    do {
        guard let appearance else { throw QuarterAppearance.Failure.invalidMaterial }
        try DistrictBenchmark.run(layout: layout, decoration: decoration, pointLight: pointLight,
                                  cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity, width: width, height: height, appearance: appearance)
    } catch {
        FileHandle.standardError.write(Data("Offscreen benchmark failed: \(error)\n".utf8))
        exit(1)
    }
case .smoke(let outputDirectory):
    do {
        let export = try outputDirectory.map { try SmokeFrameExport(path: $0) }
        try BootstrapSmoke.draw(layout: layout, decoration: decoration, pointLight: pointLight, cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity, export: export)
    } catch {
        print("Monsoon Republic smoke failed: \(error)")
        exit(1)
    }
case .windowSmoke(let intervalsURL):
    do {
        let count = try NativeStreetApp.probeWindow(layout: layout, title: "Monsoon Republic · Presentation Check",
                                                    decoration: decoration, pointLight: pointLight, intervalsURL: intervalsURL,
                                                    frameRate: .sixty, cameraOccluders: cameraOccluders,
                                                    cameraContinuity: cameraContinuity, instancedMaterials: appearance?.surfaces,
                                                    frontageMaterial: appearance?.frontage, directionalShadow: appearance?.shadows,
                                                    environment: appearance?.environment, cameraStatusChanged: cameraStatusChanged)
        print("Monsoon Republic window presented \(count) Metal drawables.")
    } catch {
        print("Monsoon Republic window smoke failed: \(error). Use an unlocked Mac desktop session.")
        exit(1)
    }
case .play(let intervalsURL):
    guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex] else {
        print("The bootstrap district is missing its objective room.")
        exit(1)
    }
    var objective = StreetRouteObjective(room: room, marker: layout.goal)
    let presentation = NativeStreetPresentation(update: { scene in
        objective.advance(scene)
        return objective.instruction
    }, reset: { objective.reset() })
    NativeStreetApp.run(layout: layout, title: "Monsoon Republic · Varsha Quarter", presentation: presentation,
                        decoration: decoration, pointLight: pointLight, intervalsURL: intervalsURL, frameRate: .sixty,
                        cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity, instancedMaterials: appearance?.surfaces,
                        frontageMaterial: appearance?.frontage, directionalShadow: appearance?.shadows,
                        environment: appearance?.environment, cameraStatusChanged: cameraStatusChanged)
}
