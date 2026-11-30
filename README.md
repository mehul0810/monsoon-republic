# Monsoon Republic

Native macOS game project built on [AEGIS Engine](https://github.com/mehul0810/aegis-engine). The current playable prototype is Varsha Quarter, a fictional 250 × 250 metre district. The original bootstrap district remains available for regression tests.

On Apple Silicon with macOS 14+ and Xcode/Swift 6:

    swift test
    swift run -c release monsoon-republic
    swift run -c release monsoon-republic --smoke

Move with WASD or arrows. Cross east from spawn and enter the room through its open doorway, then return to the car, press E to enter, and drive to the green marker. R resets the route and Esc closes the window. The offscreen smoke test checks that Metal renders both sides of the doorway; it does not open the game window.

The engine dependency is pinned to an exact remote revision in Package.swift; no adjacent checkout is necessary. Keep source checkouts adjacent when working on both, and update the checked-in revision and lockfile only after testing the candidate engine. GitHub-hosted CI is not enabled on this private game repository; verify changes locally before pushing.

## Varsha Quarter on Mac

The native launch opens a fictional 250 × 250 metre district with a tea shop, side lanes,
a parked car and two residents from the delivered V14 workbench. Walk east under the
teal awning until the objective changes, return to the car and press E. Drive north to
the turquoise road markers. Release the throttle to stop, press E to get out, and use
R to replay. W/S or Up/Down move, A/D or Left/Right turn, and Esc closes the window.

The two residents have baked standing poses and fitted clothing colors. The controllable
walker and car use AEGIS's existing prototype geometry. Buildings and the district
edge constrain movement. Residents and cosmetic fittings have no individual colliders.

For a local arm64 application bundle, build the release product and run
`Scripts/package-macos.sh "$(swift build -c release --show-bin-path)" NEW_DIRECTORY`.
The destination must be new. Double-click **Monsoon Republic.app** inside it.
The bundle includes the game data and Metal shader resources and runs offline.

Run its executable with `--district-frames --output-dir NEW_DIRECTORY` to export the
actual quarter's scripted shop, resident and driving views without displaying a window.
`--benchmark-offscreen 1280 720` times the same shop-to-car route. The original
`--smoke`, camera matrix and material checks continue to use the small reference fixture.
