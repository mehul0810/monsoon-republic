import AegisPlatform
import Foundation
import MonsoonWorld
import MonsoonMissions
import MonsoonAssets

let layout = try DistrictLayout.loadBootstrap()
let awning = try DistrictDecoration.roomAwning()
switch CommandLine.arguments.dropFirst().first {
case "--smoke":
    try BootstrapSmoke.draw(layout: layout, decoration: awning)
case nil:
    guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex] else {
        print("The bootstrap district is missing its objective room.")
        exit(1)
    }
    var objective = StreetRouteObjective(room: room, marker: layout.goal)
    let presentation = NativeStreetPresentation(update: { scene in
        objective.advance(scene)
        return objective.instruction
    }, reset: { objective.reset() })
    NativeStreetApp.run(layout: layout, title: "Monsoon Republic · Development Build", presentation: presentation, decoration: awning)
default:
    print("Usage: monsoon-republic [--smoke]")
    exit(2)
}
