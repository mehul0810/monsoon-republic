import AegisPlatform
import Foundation
import MonsoonWorld

let layout = try DistrictLayout.loadBootstrap()
switch CommandLine.arguments.dropFirst().first {
case "--smoke":
    try BootstrapSmoke.draw(layout: layout)
case nil:
    NativeStreetApp.run(layout: layout, title: "Monsoon Republic · Development Build")
default:
    print("Usage: monsoon-republic [--smoke]")
    exit(2)
}
