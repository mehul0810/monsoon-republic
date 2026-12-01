# V14 residents of Varsha Quarter

Dev and Ritu are private game derivatives of the supplied Monsoon Republic V14 workbench.
The exporter checks the exact workbench checksum. Ritu’s playable street mesh uses a 256 × 256 clothed base-color bake and twelve samples each of idle and walk. Her previous stationary mesh and placement are retained as authoring history. Dev's shop mesh in Assets/District uses a 256 × 256
sRGB bake, his original groom, brows and eye geometry. A separate millimetre-quantized
vertex stream stores twelve samples each for idle, walk, bench seating and greeting.
Bench seating uses the delivered frame 81 with shoes aligned to their standing location.
Units are metres. The unmodified V14 authoring original stays outside the repository.

On the authoring Mac, run from the repository root:

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --disable-autoexec \
  "$HOME/Downloads/Monsoon_Republic_NPC_Workbench_V14.blend" \
  --python-exit-code 1 --python Scripts/export-v14-street.py -- Dev Ritu
python3 Scripts/build-varsha-street.py
```

The second command uses only Python’s standard library. It adds the shop fittings and lanes to the existing route mesh, then groups
opaque draws by material. The assembled resource must fit the pinned engine's 4,096 vertices,
4,096 triangles, 16 materials and 768 KiB pack limits. The archived Dev.mesh.json here is the former stationary street-distance derivative. Both Dev and Ritu draw separately so their motion and collision share the same session state.
