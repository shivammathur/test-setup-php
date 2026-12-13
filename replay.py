"""Paired stage benchmarks. Neither candidate can be selected by the other."""
from pathlib import Path
import hashlib, json, os, platform, shutil, stat, subprocess, sys, tempfile, time

kit = Path('kit').resolve()
sample = int(sys.argv[1])
arch = platform.machine()
rows = []

def sha(file):
    h = hashlib.sha256()
    with file.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()

def digest_tree(root):
    output = {}
    for base, dirs, files in os.walk(root):
        for name in dirs + files:
            file = Path(base)/name
            info = file.lstat()
            if stat.S_ISLNK(info.st_mode):
                value = os.readlink(file)
            elif stat.S_ISREG(info.st_mode):
                value = sha(file)
            elif stat.S_ISDIR(info.st_mode):
                value = None
            else:
                raise ValueError(file)
            output[str(file.relative_to(root))] = (info.st_mode, info.st_uid, info.st_gid, value)
    return output

def record(version, test, case, trial, times, count):
    row = dict(arch=arch, sample=sample, php=version, test=test, case=case, trial=trial,
               first=next(iter(times)), files=count, control=times['control'],
               candidate=times[test], saved=round(times['control']-times[test], 6))
    print(json.dumps(row), flush=True)
    rows.append(row)

def order(name, trial):
    return ['control',name][::1 if (sample+trial)%2 else -1]

def run(d, mode, *args, **env):
    script = d/('fused.sh' if mode == 'fused' else 'control.sh')
    cmd = ['/bin/bash', 'phase.sh', script, mode, *args]
    environment = dict(os.environ, **env)
    start = time.monotonic_ns()
    subprocess.run(cmd, env=environment, check=True)
    return round((time.monotonic_ns()-start)/1e9, 6)

def prepare(d, version, source):
    d.mkdir()
    starter, main = source.read_text().split('\nPHP_DARWIN_PHASE=input\n')
    assert 'php_darwin_package_context' in main
    anchor = "<<'PHP_DARWIN_INSTALL_STATE_RUBY'\n"
    assert starter.count(anchor) == 1
    (d/'control.sh').write_text(starter+'\n')
    (d/'fused.sh').write_text(starter.replace(anchor, anchor+Path('inventory.rb').read_text()+'\n')+'\n')
    run(d, 'setup', version, d)
    assert (d/'ruby').read_text().strip().startswith('/')

def planning(d, version, repeats=4):
    host = Path((d/'prefix').read_text().strip())
    empty, partial = d/'empty', d/'partial'
    empty.mkdir()
    partial.mkdir()
    # Exact version, different version, dangling link and symlinked ancestor.
    kegs = (d/'package-kegs.txt').read_text().splitlines()
    (partial/kegs[0]).mkdir(parents=True)
    (partial/kegs[1]).with_name('1.0.0').mkdir(parents=True)
    (partial/'opt').mkdir()
    (partial/'opt'/kegs[1].split('/')[1]).symlink_to('missing')
    (partial/'etc').mkdir()
    (partial/'etc/php').symlink_to('missing')
    for case, prefix in [('host',host),('empty',empty),('partial',partial)]:
        for trial in range(repeats):
            outputs = {}
            times = {}
            for method in order('fused',trial):
                out = d/f'{case}-{trial}-{method}'
                out.mkdir()
                times[method] = run(d, method, d, prefix, out, PHP_DARWIN_RUBY=(d/'ruby').read_text().strip())
                outputs[method] = out
            for name in ('kegs','exclude','changed','linked','preserved'):
                a,b = [(outputs[k]/name).read_bytes() for k in ('control','fused')]
                assert a == b, (case,name, set(a.splitlines()) ^ set(b.splitlines()))
            record(version,'fused',case,trial,times,len((d/'managed-paths.txt').read_text().splitlines()))

def extraction(d):
    proofs = json.loads((kit/'proof.json').read_text())
    cases = ['prefix', 'full'][::1 if sample%4 < 2 else -1]
    paths = {}
    for method, proof in proofs.items():
        full = kit/(method+'.tar.zst')
        assert proof['sha256'] == sha(full) and proof['size'] == full.stat().st_size
        assert proof['php_rebuilt'] is False and proof['platform']=='Linux'
        prefix = d/(method+'.prefix.zst')
        cut = proof['prefixes'][1]
        with full.open('rb') as source:
            prefix.write_bytes(source.read(cut['bytes']))
        assert sha(prefix) == cut['sha256']
        paths[method] = {'full':full, 'prefix':prefix}

    for case in cases:
        # Replay two authenticated responses into new, private directories.
        # Avoid all writes to the runner's actual Homebrew prefix.
        omit = {'var/php-darwin/installer/install.sh', (d/'metadata').read_text().strip()}
        if case == 'prefix':
            omit.update((d/'host-0-control/exclude').read_text().splitlines())
            omit.update((d/'host-0-control/preserved').read_text().splitlines())
            omit.update(proofs['control']['frames'][1]['kegs'])
            omit.difference_update(proofs['control']['frames'][0]['kegs'])
        excludes = d/'excludes'
        excludes.write_text('\n'.join(sorted(omit))+'\n')
        for trial in range(2):
            times, results = {}, {}
            for method in order('split',trial):
                proof = proofs[method]
                offset = proof['prefixes'][0]['bytes']
                commands, reads = [], ['1-1']
                for i, frame in enumerate(proof['frames']):
                    if case == 'prefix' and i == 1:
                        break
                    sizes = ([part['size'] for part in proof['parts']] if i == 0 and method == 'split'
                             else [frame['bytes']])
                    for size in sizes:
                        commands.append(' '.join(frame['kegs'])+f'\t{offset}\t{size}\n')
                        reads.append(f'{offset}-{offset+size-1}')
                        offset += size
                file = paths[method][case]
                assert offset == file.stat().st_size
                log = d/'reads'
                log.write_text('')
                out = d/('files-'+method)
                out.mkdir()
                # Avoid immediate back-to-back writes biasing the second worker set.
                time.sleep(2)
                times[method] = run(d, 'extract', file, out, excludes, d/'managed-paths.txt',
                                    d/'package-kegs.txt', ''.join(reversed(commands)), RANGE_LOG=str(log))
                assert sorted(log.read_text().splitlines()) == sorted(reads), (log.read_text(), reads)
                results[method] = out
            before, after = [digest_tree(results[k]) for k in ('control','split')]
            assert len(before)>1000 and any(name.endswith('.rws') for name in before)
            assert before == after, [k for k in before.keys() | after.keys() if before.get(k) != after.get(k)][:10]
            record('8.1','split',case,trial,times,len(before))
            for result in results.values():
                shutil.rmtree(result)

if __name__ == '__main__':
    with tempfile.TemporaryDirectory(dir=os.environ['RUNNER_TEMP']) as tmp:
        for version in ('8.7','8.1'):
            dest = Path(tmp)/version
            prepare(dest, version, kit/(version+'.sh'))
            planning(dest, version)
        extraction(Path(tmp)/'8.1')
    Path('observations.json').write_text(json.dumps(rows,indent=2)+'\n')
