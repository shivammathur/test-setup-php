import hashlib
import json
import os
import re
import shutil
import subprocess
from pathlib import Path


def output(*args):
    result = subprocess.run(args, text=True, stdout=subprocess.PIPE)
    return result.stdout.strip() if not result.returncode else ''


def digest(path):
    path = Path(path)
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else 'missing'


v, arch, mode, ref = [os.environ[k] for k in ('SERIES', 'ARCH', 'MODE', 'ACTION_REF')]
key = f'{v}-{arch}-{mode}'
spec = json.loads(Path('expected.json').read_text())[key]
problems = []


def require(ok, message):
    if not ok:
        problems.append(message)
        print('FAIL', message)


print('Expected', ref, key, spec['name'], spec['cache'])
status = digest('/var/lib/dpkg/status-diff')
require(status == spec['dpkg'], 'cache metadata ' + status)
for path, expected in {**spec['binaries'], **spec.get('debug_file', {})}.items():
    actual = digest(path)
    print('File', path, actual)
    require(actual == expected, 'file ' + path)
if not problems:
    print('CACHE_OK', key, spec['cache'])

selected = shutil.which('php')
require(selected and Path(selected).samefile('/usr/bin/php' + v), 'active CLI')
reported = os.environ['ACTION_VERSION']
actual = output('php', '-n', '-r', 'echo PHP_VERSION," ",(int)PHP_ZTS," ",PHP_INT_SIZE;')
print('Version', actual, 'action output', reported)
require(re.fullmatch(re.escape(spec['php']) + r'(?:-[^ ]+)? 0 8', actual), 'PHP version, NTS or word size')
require(reported == spec['php'], 'action version output ' + reported)
for tool in ('php-cgi', 'php-fpm', 'php-config', 'phpize', 'phpdbg'):
    path = shutil.which(tool)
    print('Selected', tool, str(Path(path).resolve()) if path else 'missing')
    require(path and Path(path).resolve().name == tool + v, 'selected ' + tool)
for tool in ('php-cgi', 'php-fpm'):
    require('PHP ' + spec['php'] in output(tool, '-v'), 'version ' + tool)
require(output('php-config', '--version').split('-')[0] == spec['php'], 'php-config version')
api = output('php-config', '--phpapi')
require(api.isdigit() and api in output('phpize', '-v'), 'phpize API')
if mode == 'debug':
    require('phpapi-' + api in output('dpkg-query', '-W', '-f=${Provides}', 'setup-php-cache-' + v), 'debug provider')

ext = Path(output('php', '-r', 'echo ini_get("extension_dir");'))
for name, sury in spec['modules'].items():
    legacy = ref == '2.40.0' and name in spec['legacy_ppa']
    source = 'Launchpad' if legacy else 'Sury'
    expected = spec['legacy_ppa'][name] if legacy else sury
    pkg = 'php' + v + '-' + name
    path = ext / (name + '.so')
    state = output('dpkg-query', '-W', '-f=${Status} ${Architecture} ${Version}', pkg)
    installed = digest(path)
    print('Module', pkg, state, installed)
    print('Expected source', name, source, expected['deb'])
    policy = output('apt-cache', 'policy', pkg)
    print(policy)
    active = policy.partition('*** ')[2].split('/var/lib/dpkg/status')[0]
    # Check the installed revision's APT origin in addition to its package and file hashes.
    if legacy:
        require('ondrej/php/ubuntu' in active, pkg + ' Launchpad origin')
    else:
        require('setup-php-sury-mirrors.txt' in active, pkg + ' Sury origin')
    if mode == 'debug' and legacy:
        symbols = pkg + '-dbgsym'
        info = output('apt-cache', 'show', '--no-all-versions', symbols)
        print(symbols, [line for line in info.splitlines() if line.startswith('Depends:')])
        print('Installed symbols', symbols, output('dpkg-query', '-W', '-f=${Version}', symbols))
    require(state == 'install ok installed ' + arch + ' ' + expected['version'], pkg + ' version')
    require(str(path) in output('dpkg-query', '-L', pkg).splitlines(), pkg + ' file owner')
    require(installed == expected['so'], pkg + ' ' + source + ' module digest')
source_list = list(Path('/etc/apt/sources.list.d').glob('setup-php-ubuntu-sury-jammy.*'))
print('PHP sources', sorted(p.name for p in Path('/etc/apt/sources.list.d').glob('*') if 'sury' in p.name or 'ondrej' in p.name))
require(source_list, 'Sury APT source')
print('PHP smoke test')
exercise = subprocess.run(['php', 'exercise.php'])
require(exercise.returncode == 0, 'extension functionality')
if problems:
    raise SystemExit('Failed checks: ' + ', '.join(problems))
print('VERIFIED', ref, key, len(spec['modules']), 'signed packages')
