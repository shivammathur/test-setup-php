"""Validate the real install. Separately isolate JS costs on matched hardware."""
import hashlib
import itertools
import json
import os
import platform
import random
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

trial = int(os.environ['TRIAL'])
variant = os.environ['VARIANT']
result = json.loads(Path('clock.json').read_text())
assert 0 < result['before_ms'] < result['install_ms']
assert 0 < result['shell_ms'] < result['install_ms']
result['outside_shell_ms'] = result['install_ms'] - result['shell_ms']
node = result.pop('binary')
assert result['node'].startswith('v24.'), result
php = subprocess.check_output(['php', '-r', 'echo PHP_VERSION;'], text=True)
assert php.startswith('8.6.') and php == os.environ['INSTALLED_PHP'], php
composer = subprocess.check_output(['composer', '--version', '--no-ansi'], text=True)
assert composer.startswith('Composer version 2.'), composer
result.update(trial=trial, variant=variant, image=os.environ.get('ImageVersion', ''),
              php=php, composer=composer.split()[2], arch=platform.machine(),
              bytes=Path('setup-php/dist/index.js').stat().st_size)
script = Path('setup-php/src/scripts/run.sh')
digest = hashlib.sha256(script.read_bytes()).hexdigest()
result['script_sha256'] = digest
if variant == 'current':
    # Six orders per runner balance the position of each variant. Launch a
    # fresh Node process each time. Only the Bash executable is a no-op.
    names = ['current', 'loader', 'bundled']
    orders = list(itertools.permutations(names))
    random.Random(trial).shuffle(orders)
    with tempfile.TemporaryDirectory() as mock:
        Path(mock, 'bash').symlink_to('/usr/bin/true')
        env = dict(os.environ, PATH=mock+':'+os.environ['PATH'],
                   INPUT_CACHE='', INPUT_EXTENSIONS='', INPUT_TOOLS='')
        env['INPUT_PHP-VERSION'] = '8.6'
        env['INPUT_INI-FILE'] = 'production'
        for name in names:
            shutil.copyfile('bundles/'+name+'.js', 'setup-php/dist/'+name+'.js')
        def probe(name):
            start = time.perf_counter_ns()
            proc = subprocess.run([node, 'setup-php/dist/'+name+'.js'], env=env,
                                  capture_output=True, check=True, timeout=20)
            elapsed = (time.perf_counter_ns()-start)/1e6
            assert (mock+'/bash').encode() in proc.stdout, proc.stdout
            assert hashlib.sha256(script.read_bytes()).hexdigest() == digest
            return elapsed
        for name in orders[0]:
            probe(name)
        result['paired'] = [{name:probe(name) for name in order} for order in orders]
        # Separate estimate of a successful post-job invocation with no state.
        start = time.perf_counter_ns()
        subprocess.run([node, 'bundles/cache.mjs'], env=env, check=True, timeout=20)
        result['empty_post_ms'] = (time.perf_counter_ns()-start)/1e6
print('MEASUREMENT',json.dumps(result))
Path(f'sample-{trial}-{variant}.json').write_text(json.dumps(result))
