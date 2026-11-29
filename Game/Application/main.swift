import AegisPlatform
import Foundation
import MonsoonWorld
import MonsoonMissions
import MonsoonAssets

let layout = try DistrictLayout.loadBootstrap()
let pointLight = DistrictLayout.bootstrapPointLight(in: layout)
let awning = try DistrictDecoration.roomAwning()
let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments {
case let args where args == ["--smoke"] ||
    (args.count == 3 && args[0] == "--smoke" && args[1] == "--output-dir"):
    do {
        let export = try arguments.count == 3 ? SmokeFrameExport(path: arguments[2]) : nil
        try BootstrapSmoke.draw(layout: layout, decoration: awning, pointLight: pointLight, export: export)
    } catch {
        print("Monsoon Republic smoke failed: \(error)")
        exit(1)
    }
case ["--window-smoke"]:
    do {
        let count = try NativeStreetApp.probeWindow(layout: layout, title: "Monsoon Republic · Presentation Check",
                                                    decoration: awning, pointLight: pointLight)
        print("Monsoon Republic window presented \(count) Metal drawables.")
    } catch {
        print("Monsoon Republic window smoke failed: \(error). Use an unlocked Mac desktop session.")
        exit(1)
    }
case []:
    guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex] else {
        print("The bootstrap district is missing its objective room.")
        exit(1)
    }
    var objective = StreetRouteObjective(room: room, marker: layout.goal)
    let presentation = NativeStreetPresentation(update: { scene in
        objective.advance(scene)
        return objective.instruction
    }, reset: { objective.reset() })
    NativeStreetApp.run(layout: layout, title: "Monsoon Republic · Development Build", presentation: presentation, decoration: awning, pointLight: pointLight)
default:
    print("Usage: monsoon-republic [--smoke [--output-dir NEW_DIRECTORY] | --window-smoke]")
    exit(2)
}
