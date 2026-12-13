"""Repackage published assets on Linux into an ephemeral, verified replay kit."""
from pathlib import Path
import hashlib, importlib.util, json, os, shutil, sys, tempfile

assert sys.platform == 'linux'
root = Path.cwd()
spec = importlib.util.spec_from_file_location('repack', root/'tools/scripts/release/repackage-installer.py')
rep = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rep)
import archive_frames as frames

arch = sys.argv[1]
pins = json.loads(Path('pins.json').read_text())
kit = root/'kit'
kit.mkdir()
package = json.loads((rep.ROOT/'conf/package.json').read_text())
proofs = {}
compress = frames.compress
split = []

def split_aspell(source, spans, output, last, headers=b'', threads=2):
    # The producer passes complete tar records. Keep their bytes and order.
    if output.name != '0' or headers:
        return compress(source, spans, output, last, headers, threads)
    assert not last and not split and len(spans) > 2
    total = sum(size for _, size in spans)
    assert total > 400_000_000
    cut = min(range(1,len(spans)), key=lambda i: abs(2*sum(n for _, n in spans[:i])-total))
    with output.open('wb') as dest:
        for part in [spans[:cut],spans[cut:]]:
            tmp = output.with_name('half')
            compress(source, part, tmp, False, threads=threads)
            split.append(dict(raw=sum(n for _, n in part), size=tmp.stat().st_size, members=len(part)))
            with tmp.open('rb') as data:
                shutil.copyfileobj(data, dest)
            tmp.unlink()

def controller(file, dest, sha=None):
    for item, data in rep.members(file):
        if item.name == rep.CONTROLLER:
            dest.write_bytes(data.read())
    assert 'requires_store' in dest.read_text()
    if sha:
        assert rep.digest(dest) == sha

def download(v, directory):
    entry = pins[v][arch]
    file = directory/entry['name']
    origins = [f'https://github.com/{package["release_repository"]}/releases/download', package['artifact_mirror']]
    rep.fetch([f'{origin}/php-{v}/{entry["download"]}' for origin in origins], file, entry['sha256'])
    assert file.stat().st_size == entry['bytes'] and rep.digest(file) == entry['sha256']
    return entry, file

with tempfile.TemporaryDirectory() as tmp:
    directory = Path(tmp)
    # PHP 8.7 has no Aspell. Use the verified pilot directly for planning.
    entry, pilot = download('8.7', directory)
    controller(pilot, kit/'8.7.sh')
    entry, file = download('8.1', directory)
    for method in ['control', 'split']:
        out = directory/method
        frames.compress = compress if method == 'control' else split_aspell
        proof = rep.repack(file, entry, out, out/'proof')
        assert proof['platform']=='Linux' and proof['php_rebuilt'] is False
        assert proof['payload_members_unchanged'] > 1000
        archive = out/entry['name']
        metadata = json.loads((out/entry['name'].replace('.tar.zst','.json')).read_text())
        assert len(metadata['frames']) == 2 and metadata['frames'][0]['kegs'][0].startswith('Cellar/aspell/')
        prefixes = frames.prefixes(archive, metadata)
        if method == 'control':
            controller(archive, kit/'8.1.sh', proof['installer_sha256'])
        else:
            assert len(split) == 2 and sum(s['size'] for s in split) == metadata['frames'][0]['bytes']
            assert proofs['control']['frames'][1] == metadata['frames'][1]
        proofs[method] = dict(proof, size=archive.stat().st_size, frames=metadata['frames'], prefixes=prefixes,
                              parts=split.copy())
        shutil.move(archive, kit/(method+'.tar.zst'))
        print(method, json.dumps(proofs[method]), flush=True)
(kit/'proof.json').write_text(json.dumps(proofs, indent=2)+'\n')
