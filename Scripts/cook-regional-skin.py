"""Cook only 1K game-ready derivatives from the authorized matching source.

Source Blender render/textures remain private; the regional cast shares the
two original UV template families. The 512px legacy path stays unaffected.
No image is copied byte-for-byte. PBR roughness remains packed in G and all
channels share the original UV vertical orientation.
"""
from pathlib import Path
import hashlib, subprocess, sys

SIZE=1024
SOURCE_HASH='abc47223c594271421a5df083a9ab0f815731be1ce49205f361be7c540885160'

def cook(source_root, out):
    source_root=Path(source_root);out=Path(out)
    blend=source_root/'Monsoon Republic - Photo Reference Cast and 4K Body.blend'
    digest=hashlib.sha256()
    with blend.open('rb') as f:
        for block in iter(lambda:f.read(1024*1024),b''):digest.update(block)
    if digest.hexdigest()!=SOURCE_HASH:raise ValueError('Unexpected source')
    out.mkdir(parents=True,exist_ok=True)
    for actor in ('Kavya','Idris'):
        for region,size,folder in [('body','Body 4096','Baked 4K Body Skin'),
                                   ('head','Head 8K','Baked 8K Head Skin')]:
            for label,channel in [('BaseColor','base'),('Normal','normal'),('Roughness','roughness')]:
                src=source_root/folder/f'{actor} - {size} - {label}.png'
                result=subprocess.run(['ffmpeg','-v','error','-threads','1','-filter_threads','1',
                   '-i',str(src),'-vf',f'scale={SIZE}:{SIZE}:flags=lanczos,vflip',
                   '-frames:v','1','-f','rawvideo','-pix_fmt','rgba','pipe:1'],
                   check=True,stdout=subprocess.PIPE)
                data=bytearray(result.stdout)
                if len(data)!=SIZE*SIZE*4:
                    raise ValueError(f'Invalid map {actor} {region} {channel}')
                if channel=='roughness':
                    for i in range(0,len(data),4):
                        v=data[i];data[i:i+4]=bytes((0,v,0,255))
                name=f'regional-{actor.lower()}-skin-{region}-{channel}.rgba'
                (out/name).write_bytes(data)
                print(name,len(data),hashlib.sha256(data).hexdigest(),flush=True)

if __name__=='__main__':
    if len(sys.argv)!=3:raise SystemExit('Usage: cook-regional-skin.py SOURCE_ROOT OUTPUT_DIRECTORY')
    cook(*sys.argv[1:])
