# Testing

Run `swift test` for the bundled district, walk-to-drive route, doorway collisions, and objective order and replay. Run `swift run -c release monsoon-republic --smoke` to render it offscreen on physical Apple Silicon. Run `swift run -c release monsoon-republic` to exercise the visible native window, movement, vehicle entry and exit, goal feedback, and restart.

## Native route acceptance check

Use an unlocked Mac desktop; allow the release build to finish before starting the check.

1. Launch the game. Confirm the district appears in the native window, the first objective is shown in the title, and WASD and arrow keys both work.
2. Cross east, enter through the open doorway, and walk fully into the room. The new objective should appear only after entering on foot. Try the wall next to the doorway: it should block the player, and the follow camera should not pass through it.
3. Leave via the same doorway, return to the car, and press E near it. Drive into the green marker. Confirm the route completes, then use E to exit in a clear spot.
4. Press R to restart and confirm the original position and objective are restored. Try reaching the marker before visiting the room: it must not complete the route. Switch to another app while holding a movement key; on return the game should not retain that input. Esc closes the window.

Record the exact game commit and engine pin, Mac model, display resolution, and any visible camera, control, collision or lighting issue. The offscreen smoke check validates rendered pixels; it is not a substitute for this player-facing check or a frame-pacing measurement.
