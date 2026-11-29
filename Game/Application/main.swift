import AegisPlatform
import Foundation
import MonsoonWorld
import MonsoonMissions
import MonsoonAssets

let layout = try DistrictLayout.loadBootstrap()
let pointLight = DistrictLayout.bootstrapPointLight(in: layout)
let awning = try DistrictDecoration.roomAwning()
let cameraOccluders = try DistrictDecoration.roomAwningCameraOccluders(for: awning)
let arguments: GameArguments
do {
    arguments = try GameArguments.parse(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(2)
}
switch arguments {
case .doorwayQA(let outputDirectory):
    do {
        let export = try outputDirectory.map { try SmokeFrameExport(path: $0) }
        try DoorwayQA.run(layout: layout, decoration: awning, pointLight: pointLight,
                          cameraOccluders: cameraOccluders, export: export)
    } catch {
        FileHandle.standardError.write(Data("Doorway QA failed: \(error)\n".utf8))
        exit(1)
    }
case .benchmark(let width, let height):
    do {
        try DistrictBenchmark.run(layout: layout, decoration: awning, pointLight: pointLight,
                                  cameraOccluders: cameraOccluders, width: width, height: height)
    } catch {
        FileHandle.standardError.write(Data("Offscreen benchmark failed: \(error)\n".utf8))
        exit(1)
    }
case .smoke(let outputDirectory):
    do {
        let export = try outputDirectory.map { try SmokeFrameExport(path: $0) }
        try BootstrapSmoke.draw(layout: layout, decoration: awning, pointLight: pointLight, cameraOccluders: cameraOccluders, export: export)
    } catch {
        print("Monsoon Republic smoke failed: \(error)")
        exit(1)
    }
case .windowSmoke(let intervalsURL):
    do {
        let count = try NativeStreetApp.probeWindow(layout: layout, title: "Monsoon Republic · Presentation Check",
                                                    decoration: awning, pointLight: pointLight, intervalsURL: intervalsURL,
                                                    frameRate: .sixty, cameraOccluders: cameraOccluders)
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
    NativeStreetApp.run(layout: layout, title: "Monsoon Republic · Development Build", presentation: presentation,
                        decoration: awning, pointLight: pointLight, intervalsURL: intervalsURL, frameRate: .sixty,
                        cameraOccluders: cameraOccluders)
}
