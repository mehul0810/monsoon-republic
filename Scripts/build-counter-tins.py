"""Produce two sizes of an original brass countertop container.

Run Blender --background --factory-startup --disable-autoexec --python-exit-code 1
--python Scripts/build-counter-tins.py -- AEGIS_CHECKOUT NEW_OUTPUT_DIRECTORY
Use the game's pinned checkout. For each tier (near, small), run:
aegis-benchmark --compile-static-gltf OUT/TIER/embedded/prop.gltf OUT/counter-tin-TIER.mesh.json
"""
from pathlib import Path
import runpy
import sys

import bpy

scripts, out = (Path(x).resolve() for x in sys.argv[sys.argv.index("--")+1:])
lathe = runpy.run_path(str(scripts / "Scripts/blender_lathe.py"))["lathe"]
export = runpy.run_path(str(scripts / "Scripts/generate-blender-storefront.py"))["export"]
out.mkdir()
for tier, count in (("near", 8), ("small", 6)):
    folder = out / tier
    folder.mkdir()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = "METRIC"
    mesh = lathe("Lidded tin", [(0.133, 0), (0.139, 0.205), (0.101, 0.234)], count, 44)
    mat = bpy.data.materials.new("Antique brass")
    mat.use_nodes = True
    mat.use_backface_culling = True
    shader = mat.node_tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (0.64, 0.34, 0.10, 1)
    shader.inputs["Metallic"].default_value = 1
    shader.inputs["Roughness"].default_value = 0.4
    mesh.materials.append(mat)
    obj = bpy.data.objects.new("prop", mesh)
    bpy.context.scene.collection.objects.link(obj)
    source = folder / "prop.blend"
    bpy.ops.wm.save_as_mainfile(filepath=str(source))
    export("prop", source, folder / "embedded")
