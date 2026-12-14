"""Only on Linux. Recompress individual tar streams for isolated reader tests.
These are private replay inputs, never installable assets. Only the original
authenticated release supplies the controller, inventory and logical groups.
"""
from pathlib import Path
import tarfile
from cuts import cuts,layouts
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
    boundaries=[0]+[p['bytes'] for p in entry['prefixes']]+[entry['bytes']]
    seen=set()
    with archive.open('rb') as source:
        for i,(a,b) in enumerate(zip(boundaries,boundaries[1:])):
            kegs=entry['prefixes'][i-1]['kegs'] if i else []
            kind='base' if not i else ('aspell' if kegs[0].startswith('Cellar/aspell/') else 'icu')
            part=dict(kegs=kegs,kind=kind,variants={})

            original=kit/f'{i}.control'
            original.write_bytes(source.read(b-a))
            plain=tmp/f'{i}.tar'
            subprocess.run(['zstd','-qdc',original],stdout=plain.open('wb'),check=True)
            part['raw_sha']=rep.digest(plain)
            part['raw']=size=plain.stat().st_size
            def record(f,start,end,count):
                return dict(file=f.name,bytes=f.stat().st_size,sha=rep.digest(f),
                            raw=end-start,start=start,entries=count)
            rows=[]
            with tarfile.open(plain,'r:') as tar:
                for m in tar:
                    assert (m.isfile() or m.issym()) and not m.issparse() and not m.islnk()
                    assert m.name not in seen and not m.name.startswith('/') and '..' not in m.name.split('/')
                    seen.add(m.name)
                    rows.append((m.name,m.offset))
            part['variants'][kind]=[record(original,0,size,len(rows))]
            cache={}
            for label,offsets in cuts(v,kind,rows,size).items():
                assert sorted(set(offsets))==offsets
                pieces=[]
                whole=hashlib.sha256()
                for start,end in zip(offsets,offsets[1:]):
                    segment=(start,end)
                    if segment not in cache:
                        f=kit/f'{kind}-{start}-{end}.zst'
                        with plain.open('rb') as inp:
                            frames.compress(inp,[(start,end-start)],f,False,threads=2)
                        count=sum(start<=off<end for _,off in rows)
                        assert count>0
                        cache[segment]=record(f,start,end,count)
                    bit=cache[segment]
                    with subprocess.Popen(['zstd','-qdc',kit/bit['file']],stdout=subprocess.PIPE) as proc:
                        for block in iter(lambda:proc.stdout.read(1024*1024),b''):
                            whole.update(block)
                        assert proc.wait()==0
                    pieces.append(bit)
                assert whole.hexdigest()==part['raw_sha']
                part['variants'][label]=pieces
            proof['parts'].append(part)
            print(kind,part['variants'],flush=True)
assert rep.digest(kit/'controller.sh')==entry['controller']
for label,(base,aspell) in layouts(v).items():
    proof['sizes'][label]=sum(bit['bytes'] for p in proof['parts']
                             for bit in p['variants'][{'base':base,'aspell':aspell,'icu':'icu'}[p['kind']]])
assert proof['sizes']['control']==entry['bytes']
print(proof['sizes'],'limit',limit,flush=True)
(kit/'proof.json').write_text(json.dumps(proof,indent=2)+'\n')
