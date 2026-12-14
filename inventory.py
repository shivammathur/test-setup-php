from pathlib import Path
import json,os,subprocess,tempfile,time
result=[]
def run(method,step,*args,**env):
    cmd=['/bin/bash','phase.sh','kit/'+method+'/definitions.sh',step,*args]
    start=time.monotonic_ns()
    subprocess.run(cmd,env=dict(os.environ,**env),check=True)
    return round((time.monotonic_ns()-start)/1e9,6)
with tempfile.TemporaryDirectory() as root:
    d=Path(root)
    run('control','setup','8.7',d)
    prefix=(d/'prefix').read_text().strip()
    ruby=(d/'ruby').read_text().strip()
    for kind in ['host','empty','mixed']:
        if kind!='host':
            test=d/kind
            test.mkdir()
            prefix=str(test)
            if kind=='mixed':
                for k in (d/'package-kegs.txt').read_text().splitlines()[::3]:
                    (test/k).mkdir(parents=True,exist_ok=True)
                (test/'bin').mkdir(exist_ok=True)
                (test/'bin/php').symlink_to('../other')
        baseline=None
        for i in range(4):
            pair={}
            order=['control','combined']
            if (i+int(os.environ['SAMPLE']))%2:order.reverse()
            for variant in order:
                outputs=[d/f for f in ['kegs','exclude','changed','linked','preserved']]
                for f in outputs:f.unlink(missing_ok=True)
                pair[variant]=run(variant,'inventory' if variant=='control' else 'combined',d,prefix,PHP_DARWIN_RUBY=ruby)
                contents=[f.read_bytes() for f in outputs]
                if baseline is None:baseline=contents
                assert baseline==contents,(kind,i,variant)
            result.append(dict(kind=kind,**pair))
Path('evidence/inventory.json').write_text(json.dumps(result))
print('INVENTORY',json.dumps(result))
