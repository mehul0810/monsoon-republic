import AegisPlatform
import AegisMetal
import Foundation
import MonsoonWorld
import MonsoonMissions
import MonsoonAssets

let layout = try DistrictLayout.loadBootstrap()
let pointLight = DistrictLayout.bootstrapPointLight(in: layout)
let awning = try DistrictDecoration.roomAwning()
let cameraOccluders = try DistrictDecoration.roomAwningCameraOccluders(for: awning)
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
switch arguments {
case .materialQA(let outputDirectory):
    do {
        let export = try SmokeFrameExport(path: outputDirectory)
        try MaterialQA.run(layout: layout, decoration: awning, pointLight: pointLight,
                           cameraOccluders: cameraOccluders, export: export)
    } catch {
        FileHandle.standardError.write(Data("Material QA failed: \(error)\n".utf8))
        exit(1)
    }
case .cameraMatrix(let outputDirectory):
    do {
        let export = try outputDirectory.map { try SmokeFrameExport(path: $0) }
        try CameraMatrixQA.run(layout: layout, decoration: awning, pointLight: pointLight,
                               cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity, export: export)
    } catch {
        FileHandle.standardError.write(Data("Camera matrix failed: \(error)\n".utf8))
        exit(1)
    }
case .doorwayQA(let outputDirectory):
    do {
        let export = try outputDirectory.map { try SmokeFrameExport(path: $0) }
        try DoorwayQA.run(layout: layout, decoration: awning, pointLight: pointLight,
                          cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity, export: export)
    } catch {
        FileHandle.standardError.write(Data("Doorway QA failed: \(error)\n".utf8))
        exit(1)
    }
case .benchmark(let width, let height):
    do {
        try DistrictBenchmark.run(layout: layout, decoration: awning, pointLight: pointLight,
                                  cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity, width: width, height: height)
    } catch {
        FileHandle.standardError.write(Data("Offscreen benchmark failed: \(error)\n".utf8))
        exit(1)
    }
case .smoke(let outputDirectory):
    do {
        let export = try outputDirectory.map { try SmokeFrameExport(path: $0) }
        try BootstrapSmoke.draw(layout: layout, decoration: awning, pointLight: pointLight, cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity, export: export)
    } catch {
        print("Monsoon Republic smoke failed: \(error)")
        exit(1)
    }
case .windowSmoke(let intervalsURL):
    do {
        let count = try NativeStreetApp.probeWindow(layout: layout, title: "Monsoon Republic · Presentation Check",
                                                    decoration: awning, pointLight: pointLight, intervalsURL: intervalsURL,
                                                    frameRate: .sixty, cameraOccluders: cameraOccluders,
                                                    cameraContinuity: cameraContinuity, cameraStatusChanged: cameraStatusChanged)
        print("Monsoon Republic window presented \(count) Metal drawables.")
    } catch {
        print("Monsoon Republic window smoke failed: \(error). Use an unlocked Mac desktop session.")
        exit(1)
    }
case .checkPlaster:
    do {
        let material = try PlasterFrontage.load()
        print("Plaster frontage ready: building \(material.buildingIndex), \(material.baseColor.width)×\(material.baseColor.height), \(material.metersPerTile) m per tile.")
    } catch {
        FileHandle.standardError.write(Data("Plaster frontage unavailable: \(error.localizedDescription)\n".utf8))
        exit(1)
    }
case .play(let intervalsURL, let plaster):
    let frontage: StreetFrontageMaterial?
    do { frontage = try plaster ? PlasterFrontage.load() : nil }
    catch {
        FileHandle.standardError.write(Data("Plaster frontage unavailable: \(error.localizedDescription)\n".utf8))
        exit(1)
    }
    guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex] else {
        print("The bootstrap district is missing its objective room.")
        exit(1)
    }
    var objective = StreetRouteObjective(room: room, marker: layout.goal)
    let presentation = NativeStreetPresentation(update: { scene in
        objective.advance(scene)
        return objective.instruction
    }, reset: { objective.reset() })
    NativeStreetApp.run(layout: layout, title: "Monsoon Republic · Development Build", presentation: presentation,
                        decoration: awning, pointLight: pointLight, intervalsURL: intervalsURL, frameRate: .sixty,
                        cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity,
                        frontageMaterial: frontage, cameraStatusChanged: cameraStatusChanged)
}
