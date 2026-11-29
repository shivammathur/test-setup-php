import os
import re
from pathlib import Path

case = os.environ['QA_CASE']
results = {}
for ref in ('main', 'before', 'develop'):
    row = Path('evidence', ref)
    status = (row / 'status').read_text().strip()
    results[ref] = status
    print(ref, case, status, flush=True)
    if status != 'verified':
        for name in ('apt.log', 'caller.log', 'uris', 'http'):
            if (row / name).exists():
                print((row / name).read_text()[-1800:])
        continue
    # main's historical Apache path on 26.04 implicitly selects PHP.
    if ref == 'main' and case == 'apache' and os.environ['QA_OS'] == '26.04':
        continue
    source = (row / 'source').read_text()
    url = (row / 'expected-url').read_text().strip().rstrip('/')
    assert url in source and url in (row / 'uris').read_text(), (url, source)
    assert 'fpr:' in (row / 'key').read_text()
    if case.startswith(('apache', 'sury-', 'mirror-')):
        fields = source.split('Components: ')[1].splitlines()[0] if 'Components: ' in source else source.split('] ')[1].split(None, 2)[2]
        expected = {'main'} if case.startswith('mirror-') and '-debug' not in case else {'main', 'main/debug'}
        assert set(fields.split()) == expected, source
    need = {'kitware': 'cmake ccache', 'bazel': 'bazel', 'bazel-current-key': 'bazel', 'blackfire': 'blackfire'}
    if case in need:
        assert (row / 'requested-packages').read_text().strip() == need[case]
    print((row / 'package').read_text(), end='')
if results['develop'] != 'verified':
    if case in {'bazel', 'mirror-apache'}:
        for ref, status in results.items():
            assert status != 'verified', results
            codes = (Path('evidence', ref) / 'http').read_text().splitlines()
            assert len(codes) == (2 if case == 'mirror-apache' else 1) and all(i.startswith('404 ') for i in codes), codes
        if case == 'mirror-apache':
            assert results['develop'] == 'update-failed'
            assert 'fpr:' in Path('evidence/develop/key').read_text()
            assert 'https://ppa.setup-php.com/ondrej/apache2/ubuntu' in Path('evidence/develop/source').read_text()
        else:
            assert results['develop'] == 'no-source'
    elif case in {'mirror-php-debug', 'mirror-apache-debug-control'}:
        # The first add_list overwrites the helper's global ppa on all three revisions.
        name = 'php' if 'php' in case else 'apache2'
        for ref, status in results.items():
            trace = Path('evidence', ref, 'calls.tsv').read_text().splitlines()
            assert len(trace) == 2 and f'/ondrej/{name}/ubuntu ' in trace[0] and f'/sp/{name}/ubuntu ' in trace[1], trace
            assert status != 'verified', results
        assert results['develop'] == ('update-failed' if name == 'php' else 'no-packages'), results
    elif case == 'mirror-php' and os.environ['QA_OS'] == '26.04':
        assert set(results.values()) == {'empty-archive'}
        for ref in results:
            assert (Path('evidence', ref, 'empty-index')).stat().st_size > 0
    elif case == 'sury-php':
        for ref, status in results.items():
            assert status == 'update-failed', results
            assert re.search(r'File has unexpected size|Hash Sum mismatch', Path('evidence', ref, 'apt.log').read_text())
    else:
        raise AssertionError(results)
elif results['before'] == 'verified':
    # A mirror rotation between downloads may change versions. When versions
    # match, the package bytes must also match between the two revisions.
    a, b = (Path('evidence', ref) for ref in ('before', 'develop'))
    if (a / 'package').read_text() == (b / 'package').read_text():
        assert (a / 'sha256').read_text().split()[0] == (b / 'sha256').read_text().split()[0]
    def fingerprints(path):
        return re.findall(r'^fpr:::::::::([^:]+):', (path / 'key').read_text(), re.M)
    assert fingerprints(a) == fingerprints(b) and fingerprints(a)
if case == 'mirror-apache-control':
    for ref in ['before', 'develop']:
        assert (Path('evidence', ref) / 'urls').read_text().splitlines() == [
            'http://127.0.0.1:18579/ondrej/apache2/ubuntu/key.gpg',
            'http://127.0.0.1:18579/keys/ondrej/apache2.gpg']
print('Comparison passed', results)
