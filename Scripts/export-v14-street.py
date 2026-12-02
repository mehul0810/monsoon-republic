"""Run with installed Blender in background, with the delivered V14 workbench already open."""
import base64
import hashlib
import json
import math
from pathlib import Path
import sys

import bpy

SOURCE_SHA = "106009be56edbf8358895d6bada4192a5320a85f97707e45148677f09f1ad633"
ROOT = Path(__file__).resolve().parents[1]


REGIONAL = ("Idris", "Elena", "Mahesh", "Lin", "Bisi", "Omar", "Sofia")


def texture(body, size=128):
    # Bake only the delivered final clothed base-color socket; no illumination or raw maps.
    mat = body.material_slots[0].material
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    shader = nodes.get("Principled BSDF")
    source = shader.inputs["Base Color"].links[0].from_socket
    emit = nodes.new("ShaderNodeEmission")
    links.new(source, emit.inputs["Color"])
    links.new(emit.outputs[0], nodes.get("Material Output").inputs["Surface"])
    image = bpy.data.images.new("Street clothing bake", size, size, alpha=False, float_buffer=(size > 128))
    target = nodes.new("ShaderNodeTexImage")
    target.image = image
    nodes.active = target
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 1
    bpy.ops.object.bake(type="EMIT", margin=3, use_clear=True)
    # Blender returns linear samples in bottom-up UV order. AEGIS uses the packed
    # first row at V=0, so keep the corresponding Blender face UVs unflipped.
    buf = image.pixels[:]
    def srgb(v):
        v = max(0, min(1, v))
        return round(255 * (12.92*v if v <= .0031308 else 1.055*v**(1/2.4)-.055))
    rgba = bytes(255 if i % 4 == 3 else srgb(v) for i, v in enumerate(buf))
    if len(set(rgba)) < 32:
        raise ValueError("Empty clothing bake")
    return dict(width=size, height=size, srgbRGBA=base64.b64encode(rgba).decode())


def extract(actor):
    prefix = f"NPC V14 | {actor}"
    scene = bpy.data.scenes[prefix]
    bpy.context.window.scene = scene
    scene.frame_set(1)
    body = bpy.data.objects[prefix + " | Skin"]
    for mod in body.modifiers:
        if mod.type == "SUBSURF":
            mod.show_render = mod.show_viewport = False
    hero = actor == "Kavya"
    shopkeeper = actor == "Dev"
    pedestrian = actor in ("Mei", "Amara", "Ritu") + REGIONAL
    detailed = hero or shopkeeper or pedestrian
    tex = texture(body, 256 if detailed else 128)
    vertices, indices, materials, submeshes = [], [], [], []
    def part(obj, tri_budget, color, mapped=False):
        graph = bpy.context.evaluated_depsgraph_get()
        mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph), depsgraph=graph)
        temp = bpy.data.objects.new("Street LOD", mesh)
        scene.collection.objects.link(temp)
        matrix = obj.matrix_world.copy()
        mesh.calc_loop_triangles()
        count = len(mesh.loop_triangles)
        dec = temp.modifiers.new("Street LOD", "DECIMATE")
        dec.ratio = min(1, tri_budget/max(count, 1))
        dec.use_collapse_triangulate = True
        graph.update()
        evaluated = temp.evaluated_get(graph)
        result = evaluated.to_mesh()
        result.calc_loop_triangles()
        print(obj.name, count, len(result.loop_triangles), flush=True)
        normal_matrix = matrix.to_3x3().inverted().transposed()
        known = {}
        start = len(indices)
        for tri in result.loop_triangles:
            a, b, c = [matrix @ result.vertices[i].co for i in tri.vertices]
            if (b-a).cross(c-a).length_squared < 1.2e-10:
                continue  # Below the pinned engine's minimum triangle area at street scale.
            for idx in tri.loops:
                loop = result.loops[idx]
                v = result.vertices[loop.vertex_index]
                p = matrix @ v.co
                n = (normal_matrix @ v.normal).normalized()
                uv = result.uv_layers.active.uv[idx].vector if mapped else (0, 0)
                key = tuple(round(k, 5) for k in (p.x,p.z,-p.y,n.x,n.z,-n.y,
                                                  max(0,min(1,uv[0])),max(0,min(1,uv[1]))))
                if key not in known:
                    known[key] = len(vertices)
                    vertices.append(list(key))
                indices.append(known[key])
        material = dict(linearColor=list(color), metallicRoughness=dict(metallic=0,roughness=.8))
        if detailed:
            roughness = .65 if mapped else .47 if "eye" in obj.name.lower() else .70
            material["metallicRoughness"]["roughness"] = roughness
        if mapped:
            material["baseColor"] = tex
        if len(indices) == start:
            raise ValueError(f"{obj.name} vanished below the engine triangle limit")
        if material not in materials:
            materials.append(material)
        submeshes.append(dict(indexStart=start,indexCount=len(indices)-start,material=materials.index(material)))
        evaluated.to_mesh_clear()
        bpy.data.objects.remove(temp, do_unlink=True)
        bpy.data.meshes.remove(mesh)
    part(body, 3000 if hero else 2450 if shopkeeper else 1150 if pedestrian else 880, (1,1,1), True)
    objects = bpy.data.collections[prefix+" | actor"].objects
    scalp = next(o for o in objects if "scalp underlay" in o.name)
    hair = next(o for o in objects if o.type == "CURVE" and "brow" not in o.name)
    hair_color = hair.material_slots[0].material.diffuse_color[:3]
    body_vertices = len(vertices)
    part(scalp, 110 if detailed else 76, hair_color)
    # Merge the actual groom fibers into a coarse continuous shell for street distance.
    hair.data.bevel_depth = .003 if shopkeeper else .004
    graph = bpy.context.evaluated_depsgraph_get()
    groom_mesh = bpy.data.meshes.new_from_object(hair.evaluated_get(graph), depsgraph=graph)
    groom = bpy.data.objects.new("Street groom shell", groom_mesh)
    scene.collection.objects.link(groom)
    groom.matrix_world = hair.matrix_world.copy()
    remesh = groom.modifiers.new("Merge fibers", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = .006 if shopkeeper else .008
    graph.update()
    part(groom, 270 if shopkeeper else 182 if hero else 160, hair_color)
    if hero or shopkeeper:
        import runpy
        add_locks = runpy.run_path(str(ROOT/"Scripts"/"build-v14-hair.py"))["add_locks"]
        add_locks(groom, hair, hero, vertices, indices, materials, submeshes, graph)
    def iris_disc(obj):
        # Decimation left holes in the tiny iris caps. Span the actual authored iris
        # outline with one shallow intact disc just in front of the eyeball.
        evaluated = obj.evaluated_get(graph)
        mesh = evaluated.to_mesh()
        pts = [obj.matrix_world @ v.co for v in mesh.vertices]
        evaluated.to_mesh_clear()
        lo = [min(p[k] for p in pts) for k in range(3)]
        hi = [max(p[k] for p in pts) for k in range(3)]
        cx, height = (lo[0]+hi[0])/2, (lo[2]+hi[2])/2
        rx, ry = (hi[0]-lo[0])/2, (hi[2]-lo[2])/2
        front = -lo[1]+.0013
        first, start = len(vertices), len(indices)
        vertices.append([round(cx,5),round(height,5),round(front,5),0,0,1,.5,.5])
        for k in range(9):
            c,s = math.cos(2*math.pi*k/9),math.sin(2*math.pi*k/9)
            vertices.append([round(cx+rx*c,5),round(height+ry*s,5),round(front-.0007,5),
                             round(.18*c,5),round(.18*s,5),.98367,.5+.5*c,.5+.5*s])
        for k in range(9):
            indices.extend((first,first+1+k,first+1+(k+1)%9))
        pixels=bytearray()
        for y in range(32):
            for x in range(32):
                radius=math.hypot(x-15.5,y-15.5)/16
                ring=max(0,min(1,(radius-.40)*7,(1-radius)*5))
                pixels.extend((round(27+41*ring),round(22+25*ring),round(19+15*ring),255))
        mat=dict(linearColor=[1,1,1],metallicRoughness=dict(metallic=0,roughness=.36),
                 baseColor=dict(width=32,height=32,srgbRGBA=base64.b64encode(pixels).decode()))
        if mat not in materials: materials.append(mat)
        submeshes.append(dict(indexStart=start,indexCount=27,material=materials.index(mat)))

    for obj in objects:
        if "sclera" in obj.name:
            part(obj, 64 if shopkeeper else 26, (.44,.40,.35) if hero or shopkeeper else (.65,.61,.54))
        elif "Iris" in obj.name:
            if hero or shopkeeper:
                iris_disc(obj)
            else:
                part(obj, 22, (.032,.020,.014))
        elif detailed and "brow" in obj.name.lower() and obj.type == "CURVE":
            # Preserve the actual character's brows at gameplay distance.
            obj.data.bevel_depth = max(obj.data.bevel_depth, .0014)
            part(obj, 72, hair_color)
    for number, material in enumerate(materials):
        material["id"] = number
    floor = min(v[1] for v in vertices)
    for v in vertices:
        v[1] = round(v[1] - floor, 5)
    height = max(v[1] for v in vertices)
    if not 1.5 <= height <= 1.95 or len(indices) > (12288 if detailed else 4050):
        raise ValueError((actor,height,len(indices)))
    out = ROOT/"Art"/"Characters"/"v14-street"/(actor+".mesh.json")
    if detailed:
        import runpy
        out = ROOT/"Assets"/"District"/(actor.lower()+".mesh.json")
        bake = runpy.run_path(str(ROOT/"Scripts"/"bake-kavya-motion.py"))["bake"]
        attachments = {}
        if actor in REGIONAL:
            fit = runpy.run_path(str(ROOT/"Scripts"/"regional-workwear.py"))["fit_workwear"]
            attachments = fit(actor,vertices,indices,materials,submeshes)
            if len(indices)>12288:
                raise ValueError(f"{actor} exceeds the gameplay triangle budget")
        body_triangles = indices[submeshes[0]['indexStart']:
                                 submeshes[0]['indexStart'] + submeshes[0]['indexCount']]
        bake(scene, body, vertices, body_vertices, floor, out.with_name(actor.lower()+".poses"),
             shop_resident=shopkeeper, pedestrian=pedestrian, accessory_bones=attachments, regional_extended=actor in ("Idris", "Elena", "Mahesh"),
             body_triangles=body_triangles if hero else None)
    out.write_text(json.dumps(dict(version=5,vertices=vertices,indices=indices,
                                   materials=materials,submeshes=submeshes),separators=(",",":"))+"\n")
    print(actor, "height", height, "triangles",len(indices)//3, "vertices",len(vertices),flush=True)


if hashlib.sha256(Path(bpy.data.filepath).read_bytes()).hexdigest() != SOURCE_SHA:
    raise ValueError("Expected the delivered V14 workbench")
requested = sys.argv[sys.argv.index("--")+1:]
for name in requested:
    if name not in ("Dev","Ritu","Kavya","Mei","Amara") + REGIONAL:
        raise ValueError(name)
    extract(name)
