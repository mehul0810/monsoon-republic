# Testing

Run `swift test` for the bundled district, walk-to-drive route, doorway collisions, and objective order and replay. Run `swift run -c release monsoon-republic --smoke` to render it offscreen on physical Apple Silicon. Run `swift run -c release monsoon-republic` to exercise the visible native window, movement, vehicle entry and exit, goal feedback, and restart.

## Native route acceptance check

Use an unlocked Mac desktop; allow the release build to finish before starting the check.

1. Launch the game. Confirm the district appears and the first objective is in the window title. W/S or Up/Down move forward/backward; A/D or Left/Right turn rather than strafe. Confirm both sets work.
2. The player starts facing along the street, with the room directly to the right. Turn right in place roughly 90°, then walk through the opening and a step into the room. The title should change only after entering on foot. Try the wall next to the doorway: it should block the player, and the follow camera should not pass through it.
3. Leave via the same doorway. Return to the street and walk toward the car, which starts five metres ahead of the original spawn. Press E near it. Drive straight toward the green marker; the route should complete. Release the throttle and let the car come to a stop before pressing E to exit, leaving room on at least one side.
4. Press R to restart and confirm the original position and objective are restored. Try reaching the marker before visiting the room: it must not complete the route. Switch to another app while holding a movement key; on return the game should not retain that input. Esc closes the window.

Record the exact game commit and engine pin, Mac model, display resolution, and any visible camera, control, collision or lighting issue. The offscreen smoke check validates rendered pixels; it is not a substitute for this player-facing check or a frame-pacing measurement.
