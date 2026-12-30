import os, subprocess, sys, time, hashlib, json
from pathlib import Path
base = sys.argv[1]
scripts = Path(__file__).resolve().parent
src = Path(base + '.sh').read_bytes()
assert hashlib.sha256(src).hexdigest() == json.loads((scripts/'installers.json').read_text())[os.environ['PHP_VERSION']]
script = src.decode()
def before(needle, marker):
    global script
    assert script.count(needle) == 1, needle
    script = script.replace(needle, 'echo MARK ' + marker + ' >&2\n' + needle)
before('    status=$(curl --retry', 'fetch "${1:0:23}"')
script = script.replace(" -w '%{http_code}'",r" -w '%{http_code}%{stderr}NET %{http_code} %{size_download} %{time_starttransfer} %{time_total}\n'")
script = script.replace('php_darwin_start_archive_hash() { actual_hash=', 'php_darwin_start_archive_hash() { echo MARK fetched >&2; actual_hash=')
before('case "$(tar --version)"', 'hashed')
before('bash -n "$tmp_dir/install.sh"', 'controller_read')
needle = 'PHP_DARWIN_OMITTED_KEGS="$omitted_kegs"'
assert script.count(needle)==1
script = script.replace(needle, '''echo MARK instrument >&2
LC_ALL=C awk -f "$MARKER_FILE" "$tmp_dir/install.sh" > "$tmp_dir/instrumented.sh" || exit 1
echo MARK instrumented >&2
'''+needle).replace('  bash "$tmp_dir/install.sh" "$version"', '  bash "$tmp_dir/instrumented.sh" "$version"')
copy = Path(base+'.instrumented.sh')
copy.write_text(script)
env = dict(os.environ, MARKER_FILE=str(scripts/'stages.awk'))
env.pop('BASH_ENV', None)
with open(base+'.events', 'w') as out:
    start = time.monotonic()
    proc = subprocess.Popen(['bash', str(copy), *sys.argv[3:]], env=env, stderr=subprocess.STDOUT, stdout=subprocess.PIPE, text=True)
    for line in proc.stdout:
        if line.startswith('MARK '):
            print('PROFILE %.6f' % (time.monotonic()-start), line[5:].strip(), file=out, flush=True)
        else:
            print(line,end='',flush=True)
    status = proc.wait()
    total = time.monotonic()-start
    print('PROFILE %.6f done' % total, file=out)
Path(base+'.time').write_text('%.3f\n'%total)
sys.exit(status)
