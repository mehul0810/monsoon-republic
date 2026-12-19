import AegisPlatform
import AegisMetal
import Foundation
import MonsoonWorld
import MonsoonMissions
import MonsoonAssets

if CommandLine.arguments.dropFirst().elementsEqual(["--engine-revision"]) {
    print(RegionalResolution.engineRevision)
    exit(0)
}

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
case .play, .fullWorld, .varsha250m, .varshaCapture, .bungalowFrames, .meetIdris, .presentationReplay, .benchmark, .districtFrames, .regionalSurvey, .spatialComparison, .windowSmoke: isQuarter = true
default: isQuarter = false
}
let layout = switch arguments {
case .windowSmoke: try DistrictLayout.loadQuarterFixture()
case .play, .bungalowFrames: KavyaBungalow.layout
case .varsha250m, .varshaCapture: try DistrictLayout.loadQuarterFixture()
default: try isQuarter ? DistrictLayout.loadRegion() : DistrictLayout.loadBootstrap()
}
let pointLight = DistrictLayout.bootstrapPointLight(in: layout)
let awning = try DistrictDecoration.roomAwning()
let cameraOccluders = try KavyaBungalow.isLayout(layout) ? .empty : DistrictDecoration.roomAwningCameraOccluders(for: awning)
let decoration = try KavyaBungalow.isLayout(layout) ? awning : (isQuarter ? DistrictDecoration.quarterArt() : DistrictDecoration.routeDecoration())
let appearance = try isQuarter ? QuarterAppearance() : nil
switch arguments {
case .bungalowFrames(let path, let fullResolution):
    do {
        guard let appearance else { throw QuarterAppearance.Failure.invalidMaterial }
        let start = ProcessInfo.processInfo.systemUptime
        let renderer = try QuarterPlayRenderer(layout: layout, art: decoration, appearance: appearance, occluders: cameraOccluders)
        let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
        print(String(format: "Bungalow renderer initialization %.2f ms; masonry maps %d, logical mip bytes %d; device-reported allocation %llu bytes.",
                     elapsed, renderer.masonryBudget.textures, renderer.masonryBudget.logicalBytes,
                     renderer.device.currentAllocatedSize))
        try BungalowQA.run(renderer:renderer,export:SmokeFrameExport(path:path),fullResolution:fullResolution)
    } catch {
        FileHandle.standardError.write(Data("Bungalow capture failed: \(error)\n".utf8))
        exit(1)
    }
case .varshaCapture(let path, let mode):
    do {
        guard let appearance else { throw QuarterAppearance.Failure.invalidMaterial }
        let export = try SmokeFrameExport(path: path)
        try VarshaCaptureHost().run(make: {
            try QuarterPlayRenderer(layout: layout, art: decoration, appearance: appearance, occluders: cameraOccluders)
        }) { renderer, width, height in
            try QuarterMotionQA.run(renderer: renderer, layout: layout, width: width, height: height,
                                    export: export, study: .varshaRoute, replayMode: mode)
        }
    } catch {
        FileHandle.standardError.write(Data("Varsha replay failed: \(error)\n".utf8))
        exit(1)
    }
case .regionalSurvey(let path, _), .districtFrames(let path, _):
    let regional: Bool
    if case .regionalSurvey = arguments { regional = true } else { regional = false }
    let study: DistrictFrameStudy
    if case .districtFrames(_, let value) = arguments { study = value } else { study = .district }
    let passMotion: Bool
    if case .regionalSurvey(_, let value) = arguments { passMotion = value } else { passMotion = false }
    do {
        guard let appearance else { throw QuarterAppearance.Failure.invalidMaterial }
        let renderer = try QuarterPlayRenderer(layout: layout, art: decoration, appearance: appearance, occluders: cameraOccluders)
        try QuarterMotionQA.run(renderer: renderer, layout: layout, width: 1024, height: 576, export: SmokeFrameExport(path: path), study: study, regionalSurvey: regional, capturePassMotion: passMotion)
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
case .benchmark(let width, let height, let profileRenderPasses):
    do {
        guard let appearance else { throw QuarterAppearance.Failure.invalidMaterial }
        let start = ProcessInfo.processInfo.systemUptime
        let renderer = try QuarterPlayRenderer(layout: layout, art: decoration, appearance: appearance, occluders: cameraOccluders)
        let setup = (ProcessInfo.processInfo.systemUptime - start) * 1000
        print(String(format: "Renderer initialization %.2f ms, including %.2f ms for tea daylight",
                     setup, renderer.teaDaylightSetupMilliseconds))
        try QuarterMotionQA.run(renderer: renderer, layout: layout, width: width, height: height, export: nil, profileRenderPasses: profileRenderPasses)
    } catch {
        FileHandle.standardError.write(Data("Offscreen benchmark failed: \(error)\n".utf8))
        exit(1)
    }
case .spatialComparison(let outputDirectory):
    do {
        guard let appearance else { throw QuarterAppearance.Failure.invalidMaterial }
        let renderer = try QuarterPlayRenderer(layout: layout, art: decoration, appearance: appearance, occluders: cameraOccluders)
        try QuarterSpatialQA.run(renderer: renderer, layout: layout, outputDirectory: outputDirectory)
    } catch {
        FileHandle.standardError.write(Data("Spatial comparison failed: \(error)\n".utf8))
        exit(1)
    }
case .smoke(let outputDirectory):
    do {
        let export = try outputDirectory.map { try SmokeFrameExport(path: $0) }
        let prepared = try await BootstrapSmoke.prepare(layout: layout)
        try BootstrapSmoke.draw(prepared: prepared, layout: layout, decoration: decoration, pointLight: pointLight, cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity, export: export)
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
case .play, .fullWorld, .varsha250m, .meetIdris, .presentationReplay:
    let objectiveLayout = try KavyaBungalow.isLayout(layout) ? DistrictLayout.loadBootstrap() : layout
    guard let room = objectiveLayout.interiors[DistrictLayout.bootstrapRoomIndex] else {
        print("The bootstrap district is missing its objective room.")
        exit(1)
    }
    do {
        guard let appearance else { throw QuarterAppearance.Failure.invalidMaterial }
        let renderer = try QuarterPlayRenderer(layout: layout, art: decoration, appearance: appearance, occluders: cameraOccluders)
        switch arguments {
        case .play(let intervalsURL):
            QuarterPlayWindow.run(renderer: renderer, layout: layout, room: room, output: intervalsURL)
        case .fullWorld:
            QuarterPlayWindow.run(renderer: renderer, layout: layout, room: room, output: nil)
        case .varsha250m:
            QuarterPlayWindow.run(renderer: renderer, layout: layout, room: room, output: nil)
        case .meetIdris:
            let session = try IdrisPlaytestStart.session(layout)
            QuarterPlayWindow.run(renderer: renderer, layout: layout, room: room, output: nil,
                                  initialSession: session)
        case .presentationReplay(let intervalsURL, let visitDev):
            let replay = try QuarterPresentationReplay(layout: layout, visitDev: visitDev)
            print(visitDev ? "Prepared route: Dev greeting and shop visit" : "Prepared route: shop through-route")
            QuarterPlayWindow.run(renderer: renderer, layout: layout, room: room, output: intervalsURL,
                                  replay: replay)
        default: break
        }
    } catch {
        FileHandle.standardError.write(Data("Monsoon Republic could not start: \(error)\n".utf8))
        exit(1)
    }
}
