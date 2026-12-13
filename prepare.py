"""Only on Linux. Recompress individual tar streams for isolated reader tests.
These are private replay inputs, never installable assets. Only the original
authenticated release supplies the controller, inventory and logical groups.
"""
from pathlib import Path
import hashlib, importlib.util, json, os, shutil, sys, subprocess, tempfile
assert sys.platform == 'linux'
spec=importlib.util.spec_from_file_location('rep',Path('tools/scripts/release/repackage-installer.py').resolve())
rep=importlib.util.module_from_spec(spec)
spec.loader.exec_module(rep)
import archive_frames as frames
v,arch=sys.argv[1:3]
entry=json.loads(Path('inputs.json').read_text())[v][arch]
package=json.loads((rep.ROOT/'conf/package.json').read_text())
limit=frames.CONFIG['max_archive_bytes'][v]
kit=Path('kit')
kit.mkdir()
assert frames.CONFIG['compression_level']==19 and frames.CONFIG['compression_long']==27
proof={'version':v,'arch':arch,'max_bytes':limit,'sha256':entry['sha256'],'parts':[],'sizes':{}}
with tempfile.TemporaryDirectory() as temp:
    tmp=Path(temp)
    archive=tmp/entry['name']
    origins=[f'https://github.com/{package["release_repository"]}/releases/download',package['artifact_mirror']]
    rep.fetch([f'{base}/php-{v}/{entry["download"]}' for base in origins],archive,entry['sha256'])
    assert rep.digest(archive)==entry['sha256'] and archive.stat().st_size==entry['bytes']
    for member,stream in rep.members(archive):
        if member.name==rep.CONTROLLER: (kit/'controller.sh').write_bytes(stream.read())
        if member.name=='var/php-darwin/'+entry['name'].replace('.tar.zst','.json'):
            metadata=json.loads(stream.read())
    assert frames.prefixes(archive,metadata)==entry['prefixes']
    assert metadata['php_version']==v and metadata['architecture']==arch
    cuts=[0]+[p['bytes'] for p in entry['prefixes']]+[entry['bytes']]
    offset=0
    with archive.open('rb') as source:
        for i,(a,b) in enumerate(zip(cuts,cuts[1:])):
            part={'kegs':entry['prefixes'][i-1]['kegs'] if i else [],'variants':{}}
            original=kit/f'{i}.control'
            original.write_bytes(source.read(b-a))
            plain=tmp/f'{i}.tar'
            subprocess.run(['zstd','-qdc',original],stdout=plain.open('wb'),check=True)
            digest=rep.digest(plain)
            part.update(raw=plain.stat().st_size,raw_sha=digest)
            for name,level,window in [('control',19,27),('level15',15,27),('window25',19,25),('fast',12,23)]:
                dest=kit/f'{i}.{name}'
                if name!='control':
                    frames.CONFIG.update(compression_level=level,compression_long=window)
                    with plain.open('rb') as stream:
                        frames.compress(stream,[(0,plain.stat().st_size)],dest,False,threads=2)
                    with subprocess.Popen(['zstd','-qdc',dest],stdout=subprocess.PIPE) as proc:
                        check=hashlib.file_digest(proc.stdout,'sha256').hexdigest()
                        assert proc.wait()==0 and check==digest
                size=dest.stat().st_size
                part['variants'][name]={'bytes':size,'sha':rep.digest(dest)}
                proof['sizes'][name]=proof['sizes'].get(name,0)+size
            proof['parts'].append(part)
            print(i,part['raw'],proof['sizes'],flush=True)
assert proof['sizes']['control']==entry['bytes']
(kit/'proof.json').write_text(json.dumps(proof,indent=2)+'\n')
