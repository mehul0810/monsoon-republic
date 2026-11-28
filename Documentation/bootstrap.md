# Bootstrap

The scene is straight by design so tests can validate walking, vehicle entry, and reaching the destination without camera or steering input. It is separate from the AEGIS sample data. The engine dependency is pinned; the normal build fetches it from GitHub and never assumes a sibling checkout.

The small hand-authored awning remains in the game repo under Assets/Environment. The offscreen smoke compares the same initial shot with and without the mesh and checks that pixels change. It is a pipeline proof, not production-quality art.
