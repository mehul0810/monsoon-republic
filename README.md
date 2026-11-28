# Monsoon Republic

Native macOS game project built on [AEGIS Engine](https://github.com/mehul0810/aegis-engine). This is an integration bootstrap with a small procedural test district, not the first production gameplay slice.

On Apple Silicon with macOS 14+ and Xcode/Swift 6:

    swift test
    swift run -c release monsoon-republic
    swift run -c release monsoon-republic --smoke

Move with WASD or arrows. Cross east from spawn and enter the room through its open doorway, then return to the car, press E to enter, and drive to the green marker. R resets the route and Esc closes the window. The offscreen smoke test checks that Metal renders both sides of the doorway; it does not open the game window.

The engine dependency is pinned to an exact remote revision in Package.swift; no adjacent checkout is necessary. Keep source checkouts adjacent when working on both, and update the checked-in revision and lockfile only after testing the candidate engine. GitHub-hosted CI is not enabled on this private game repository; verify changes locally before pushing.
