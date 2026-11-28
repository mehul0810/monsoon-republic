# Architecture

Game/Application launches the SwiftPM executable through the AEGIS AppKit host. MonsoonWorld loads the bundled district from World/Districts and submits it to the engine's validated scene decoder. AEGIS owns simulation and Metal rendering, while MonsoonMissions owns the visit-room/drive/replay rules. The game passes objective text and reset callbacks to the AppKit host. Game-specific systems, authored world, assets and narrative live in their own folders; currently most are reserved, not implemented.
