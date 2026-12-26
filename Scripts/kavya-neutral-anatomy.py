import bpy, hashlib, math
from mathutils import Vector
from pathlib import Path
CC0_BASE_SHA256 = '3c121505651140ceb4d69fd1d8923f7788ffadd81672f5be14845a5f2c75c137'

def fit_kavya(body,scene,base_library,blend=0.70):
    with Path(base_library).open('rb') as stream:
        if hashlib.file_digest(stream,'sha256').hexdigest()!=CC0_BASE_SHA256:
            raise ValueError('Unexpected anatomical base; verify Blender Studio CC0 bundle provenance')
    # The CC0 female base and Kavya have exact polygon-index correspondence.
    # Do not touch the body/wardrobe below the neck. The existing facial
    # shape keys were all stacked relative to Basis (including expression),
    # produce a neutral hero with restrained identity deltas instead.
    with bpy.data.libraries.load(str(base_library),link=False) as (available,loaded):
        assert 'GEO-body_female_realistic' in available.objects
        loaded.objects=['GEO-body_female_realistic']
    reference=loaded.objects[0]
    scene.collection.objects.link(reference)
    reference.hide_render=True
    bpy.context.view_layer.update()
    assert len(body.data.vertices)==len(reference.data.vertices)
    assert all(tuple(a.vertices)==tuple(b.vertices) for a,b in zip(body.data.polygons,reference.data.polygons))
    keys=body.data.shape_keys.key_blocks;basis=keys[0].data
    weights={
      'Kavya | original facial proportions':.65,
      'Kavya | individual Gujarat portrait':.80,
      'Kavya | lineup expression and facial landmarks':.0,
      'Kavya | registered lineup landmarks':.20,
      'Kavya | straight reference nose':.45,
      'Concept | front and profile fit':.25}
    head={i for p in body.data.polygons if p.material_index==1 for i in p.vertices}
    target=[Vector(v.co) for v in basis]
    for j in head:
        # Weight only facial anatomy, blend gently through upper neck.
        x,y,z=basis[j].co
        t=max(0.,min(1.,(z-1.37)/.12));w=blend*t*t*(3-2*t)
        target[j]=basis[j].co.lerp(reference.data.vertices[j].co,w)
        for name,value in weights.items():
            target[j]+=(keys[name].data[j].co-basis[j].co)*value
    # Preserve the original weighted stack completely where not touching face.
    for j in range(len(target)):
        if j not in head:
            target[j]=basis[j].co+sum(((k.data[j].co-basis[j].co)*k.value for k in list(keys)[1:]),Vector())
    for k in list(keys)[1:]:k.value=0
    new=body.shape_key_add(name='Kavya | neutral anatomy candidate',from_mix=False)
    for i,v in enumerate(new.data):v.co=target[i]
    new.value=1.
    bpy.context.view_layer.update()
    print('NEUTRAL_FIT',len(head),blend,flush=True)
    # Original CC0 base eye centres are more reliable than a guessed eyelid
    # offset. Retain the face's original socket spacing while mapping world
    # placement from the homologous base object.
    for side in ('L','R'):
        name='GEO-body_female_realistic.eye.'+side
        with bpy.data.libraries.load(str(base_library),link=False) as (available,loaded):
            loaded.objects=[name]
        eye=loaded.objects[0]
        scene.collection.objects.link(eye)
        eye.hide_render=True
        bpy.context.view_layer.update()
        p=[body.matrix_world@reference.matrix_world.inverted()@eye.matrix_world@v.co for v in eye.data.vertices]
        centre=sum(p,Vector())/len(p)
        sclera=scene.objects['Kavya | '+side+' sclera'];iris=scene.objects['Kavya | '+side+' iris'];pupil=scene.objects['Kavya | '+side+' pupil']
        # Fit uniform eye size to the real anatomical 24 mm ball without
        # changing the body height. Move the source optical layers together.
        old=sclera.matrix_world.translation.copy()
        if (centre-old).length>.035:
            raise ValueError(f'CC0 eye fit differs by {(centre-old).length:.6f} m from fitted original {side}')
        # Socket fit from the neutral base; seat the ball slightly deeper
        # to avoid a protruding corneal silhouette in three-quarter views.
        centre.y+=.0022
        scale=0.024/max(sclera.dimensions)
        for obj in (sclera,iris,pupil):
            m=obj.matrix_world.copy()
            m.translation=centre+(m.translation-old)*scale
            for row in range(3):
                for col in range(3):m[row][col]*=scale
            if obj in (iris,pupil):
                for row in (0,2):
                    for col in range(3):m[row][col]*=1.08
            obj.matrix_world=m
        print('EYE_FIT',side,tuple(round(x,5) for x in centre),round(scale,4),flush=True)
    bpy.context.view_layer.update()
