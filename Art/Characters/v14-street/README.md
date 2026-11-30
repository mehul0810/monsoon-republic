# V14 residents of Varsha Quarter

Dev and Ritu are private game derivatives of the supplied Monsoon Republic V14 workbench.
The exact original SHA-256 is checked in the exporter. Keep the original in its authoring
location. The export reads only the named V14 scenes, evaluates their standing pose at frame 1,
and bakes the final clothed base color to a 128 × 128 sRGB texture per person. Hair uses a
decimated shell from the delivered groom and its scalp underlay. The shoe soles are grounded
at local Y=0. Units are metres. The textures contain fitted review clothing painted on the
body. These packs contain triangles and materials without a skeleton or animation clip.

On the authoring Mac, run from the repository root:

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --disable-autoexec \
  "$HOME/Downloads/Monsoon_Republic_NPC_Workbench_V14.blend" \
  --python-exit-code 1 --python Scripts/export-v14-street.py -- Dev Ritu
python3 Scripts/build-varsha-street.py
```

The second command uses the checked-in derivatives and placements and needs only Python's
standard library. It adds the shop fittings and lanes to the existing route mesh, then groups
opaque draws by material. The assembled resource must fit the pinned engine's 4,096 vertices,
4,096 triangles, 16 materials and 768 KiB pack limits. This build uses one street-distance
level of detail. Increasing resident counts requires a different mesh submission budget.
