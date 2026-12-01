# Monsoon Republic guidance

Keep game mechanics, world, narrative and assets in this repository. Put reusable engine capabilities in AEGIS and pin reviewed revisions here. Never copy private game materials to the public engine. Keep changes modular, measurable, scalable and accessible; verify the native player flow for player-facing changes. The test district is a temporary fixture, not production art.

Record game versions in `Configuration/game-versions.tsv`. When packaging a new version, append a row with three numeric components (`X.Y.Z`) and a separate integer build number greater than the previous row. Repackaging the same build uses its existing row. Use the game version and build in handoffs. Varsha names are optional milestone subtitles. Track the AEGIS dependency separately by its reviewed commit.
