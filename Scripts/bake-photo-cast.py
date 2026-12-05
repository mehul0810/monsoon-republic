"""Run in background Blender after export-photo-cast.py. Writes only the staged preview."""
import hashlib
import json
import runpy
import sys
from pathlib import Path

import bpy

approved_blend = "abc47223c594271421a5df083a9ab0f815731be1ce49205f361be7c540885160"
def digest(path):
    hashed = hashlib.sha256()
    with path.open('rb') as stream:
        for data in iter(lambda: stream.read(1024 * 1024), b''):
            hashed.update(data)
    return hashed.hexdigest()

if digest(Path(bpy.data.filepath)) != approved_blend:
    raise ValueError("Expected the approved photo reference cast")
folder = Path(sys.argv[sys.argv.index('--')+1]).resolve()
scene = bpy.data.scenes['00 | Original Kavya and Idris']
bpy.context.window.scene = scene
bake = runpy.run_path(str(Path(__file__).with_name('bake-kavya-motion.py')))['bake']
for actor in ('Kavya','Idris'):
    base = actor.lower()+'-photo'
    mesh_bytes = (folder/(base+'.mesh.json')).read_bytes()
    mesh = json.loads(mesh_bytes)
    binding = json.loads((folder/(base+'-bind.json')).read_text())
    if binding.get('meshSHA256') != hashlib.sha256(mesh_bytes).hexdigest():
        raise ValueError(f"Mismatched {actor} mesh and binding")
    rig = bpy.data.objects[actor+' | fitted study skeleton']
    scene.frame_set(1)
    raw = rig.matrix_world @ rig.pose.bones['pelvis'].head
    pelvis = binding['joints']['pelvis']
    floor = raw.z-pelvis[1]
    center = (raw.x-pelvis[0], -raw.y-pelvis[2])
    positions = mesh['vertices']
    weights = binding['vertices']
    if binding['actor'] != actor or len(weights) != len(positions) or not 0 < len(positions) <= 4096:
        raise ValueError(f"Invalid {actor} binding")
    # Full on-foot repertoire uses the existing grounded solve. The supplied
    # seated pose is a study. Its wheel fit must be evaluated in the car.
    bake(scene, None, positions, len(positions), floor, folder/(base+'.poses'),
         photo_rig=rig, photo_skin=weights, photo_center=center, photo_walk_only=actor == 'Idris',
         regional_extended=actor == 'Idris', photo_regional=actor == 'Idris')
