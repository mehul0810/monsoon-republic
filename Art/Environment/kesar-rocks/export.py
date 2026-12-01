"""Export two bounded game-ready rock GLBs from the verified Poly Haven scans.

Run with Blender in background and auto-execution disabled. Arguments after `--`
are SOURCE_DIRECTORY and OUTPUT_DIRECTORY; the source directory holds one folder
per scan in the layout provided by the official glTF download.
"""
import hashlib
from pathlib import Path
import subprocess
import sys

import bmesh
import bpy

SCANS = {
    "boulder_01": {
        "boulder_01_1k.gltf": "51487934db898b4c24072780a451e34eca5c02e3ada24a62bbc600bbc4019e92",
        "boulder_01.bin": "7f5b06503d62bd95bfe9c6b8a354a5cc8ff04a4d271a8cf87a3e3125db4232d7",
        "textures/boulder_01_arm_1k.jpg": "c57187c5746b6be913fa53846cb44ff78743e7ca5000f131c9627b99563c2b87",
        "textures/boulder_01_diff_1k.jpg": "c38f0e918f6dc16b8d386ba3cdd89805c78320c119a1ceec85856f82b09a65b8",
        "textures/boulder_01_nor_gl_1k.jpg": "0810cf6e89d89bb6eb065b4d2e2855288f5dcbd2c15c6e40ab90d462021b50aa",
    },
    "namaqualand_boulder_02": {
        "namaqualand_boulder_02_1k.gltf": "3c41b5946cd5b208673ec481a3969047665688b2fab1de99b57a7b4eedde099b",
        "namaqualand_boulder_02.bin": "0f6daa7ec9b1a92207c0b09b737ff1eec904aebc1c1eada778afa6e5eacd55c0",
        "textures/namaqualand_boulder_02_arm_1k.jpg": "e67643f5de3e2bfdd07fae1137eff0b9d86745a8c60ccac7e64b62e85ae9cee0",
        "textures/namaqualand_boulder_02_diff_1k.jpg": "e567620fa04906e023e3d3b49860dd32db39b368d72ecfc10ad005945fd4034d",
        "textures/namaqualand_boulder_02_nor_gl_1k.jpg": "2407a9915ea0cf42b164d42f548618145da892b948327fff67bef6123790a5d7",
    },
}


def verify(root, sources):
    for name, expected in sources.items():
        with (root / name).open("rb") as stream:
            data = stream.read(5_000_001)
        if len(data) > 5_000_000 or hashlib.sha256(data).hexdigest() != expected:
            raise ValueError(f"Unexpected source {root / name}")


def export(source, destination, stem):
    verify(source, SCANS[source.name])
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    bpy.ops.import_scene.gltf(filepath=str(source / f"{source.name}_1k.gltf"))
    objects = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    if len(objects) != 1:
        raise ValueError("Expected one source mesh")
    obj = objects[0]
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    # AEGIS requires lossless PNG for linear normal-map channels. Convert the
    # downloaded RGB JPEG without an sRGB transfer or a vertical flip.
    normal_path = destination / f"{stem}-normal.png"
    source_normal=source / f"textures/{source.name}_nor_gl_1k.jpg"
    decoded=bytearray(subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(source_normal),
      "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1"]))
    if len(decoded) != 1024*1024*3:
        raise ValueError("Unexpected normal map dimensions")
    # Quantized JPEG contains a few negative-Z texels. Project them to the
    # positive hemisphere required by SceneMesh's normal-map contract.
    corrected=0
    for index in range(2,len(decoded),3):
        if decoded[index] < 128:
            decoded[index]=128
            corrected+=1
    print("NORMAL_HEMISPHERE",stem,"corrected texels",corrected,flush=True)
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
                    "-s", "1024x1024", "-i", "pipe:0", "-frames:v", "1", str(normal_path)],
                   input=decoded,check=True)
    normal_image = bpy.data.images.load(str(normal_path), check_existing=False)
    normal_image.colorspace_settings.name = "Non-Color"
    replaced = 0
    for material in obj.data.materials:
        for node in material.node_tree.nodes:
            if node.type == "TEX_IMAGE" and node.image and "nor_gl" in node.image.name:
                node.image = normal_image
                replaced += 1
    if replaced != 1:
        raise ValueError(f"Expected one normal image node, found {replaced}")

    # Weld split source vertices without moving them. UVs remain per loop.
    mesh = bmesh.new()
    mesh.from_mesh(obj.data)
    bmesh.ops.remove_doubles(mesh, verts=mesh.verts, dist=0.000001)
    mesh.to_mesh(obj.data)
    mesh.free()
    modifier = obj.modifiers.new("reduce triangles", "DECIMATE")
    modifier.ratio = min(1, 2400 / len(obj.data.polygons))
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    if not 1000 <= len(obj.data.polygons) <= 3000:
        raise ValueError(f"Unexpected reduced triangle count {len(obj.data.polygons)}")

    # Blender uses Z up; glTF export converts this to Y up, preserving metres.
    points = [v.co for v in obj.data.vertices]
    lo = [min(p[i] for p in points) for i in range(3)]
    hi = [max(p[i] for p in points) for i in range(3)]
    for p in points:
        p.x -= (lo[0] + hi[0]) / 2
        p.y -= (lo[1] + hi[1]) / 2
        p.z -= lo[2]
    obj.data.update()
    print("BOULDER", stem, "triangles", len(obj.data.polygons),
          "extent XYZ metres", [round(hi[i] - lo[i], 5) for i in range(3)], flush=True)
    bpy.ops.export_scene.gltf(filepath=str(destination / f"{stem}.glb"), export_format="GLB",
                              use_selection=True, export_tangents=True, export_texcoords=True,
                              export_normals=True, export_yup=True, export_apply=True)


args = sys.argv[sys.argv.index("--") + 1:]
if len(args) != 2:
    raise SystemExit("Pass SOURCE_DIRECTORY OUTPUT_DIRECTORY after --")
source, destination = map(Path, args)
for scan, stem in (("boulder_01", "kesar-rock-a"), ("namaqualand_boulder_02", "kesar-rock-b")):
    export(source / scan, destination, stem)
