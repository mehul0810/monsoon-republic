# Monsoon Republic

Native macOS game project built on [AEGIS Engine](https://github.com/mehul0810/aegis-engine). This is an integration bootstrap with a small procedural test district, not the first production gameplay slice.

On Apple Silicon with macOS 14+ and Xcode/Swift 6:

    swift test
    swift run -c release monsoon-republic
    swift run -c release monsoon-republic --smoke

Move with WASD or arrows, press E near the car to enter, drive to the green marker, then press R to reset or Esc to close. The offscreen smoke test checks that Metal renders the game-owned district; it does not open the game window.

The engine dependency is pinned to an exact remote revision in Package.swift; no adjacent checkout is necessary. Keep source checkouts adjacent when working on both, and update the checked-in revision and lockfile only after testing the candidate engine. GitHub-hosted CI is not enabled on this private game repository; verify changes locally before pushing.
