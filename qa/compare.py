import os
import re
import sys
from pathlib import Path

case = os.environ['QA_CASE']
for ref in sys.argv[1:] or ('ppa', 'develop'):
    row = Path('evidence', ref)
    assert not (row/'retired-access').exists(), row
    status = (row/'status').read_text().strip()
    source = (row/'source').read_text() if (row/'source').exists() else ''
    url = (row/'expected-url').read_text().strip()
    requests = (row/'urls').read_text().splitlines()
    if case.startswith('apache'):
        primary = 'https://packages.sury.org/apache2/'
        mirror = 'https://ppa.setup-php.com/apache2/'
        keys = [primary + 'apt.gpg']
        if case in ('apache-key-fallback', 'apache-keys-down'):
            keys.append('https://ppa.setup-php.com/keys/sury/apache2.gpg')
        assert requests == keys, requests
        routes = (row/'apt-routes').read_text().splitlines() if (row/'apt-routes').exists() else []
        expected = {
            'apache': [primary, primary],
            'apache-key-fallback': [primary, primary],
            'apache-fallback': [primary, mirror, mirror],
            'apache-keys-down': [],
            'apache-archives-down': [primary, mirror],
        }
        assert routes == expected[case], routes
        adds = [line.split('\t')[2].split()[1] for line in (row/'calls.tsv').read_text().splitlines() if line.split('\t')[1] == 'add_list_with_fallback']
        assert adds == (routes if case.endswith('-down') else routes[:-1]), (adds, routes)
        if case.endswith('-down'):
            assert status == 'refused', status
            continue
    if case.startswith('mirror-'):
        trace = [(s.split('\t')[2]).split() for s in (row/'calls.tsv').read_text().splitlines()]
        assert len(trace) == (2 if '-debug' in case else 1)
        assert all(call[1] == url for call in trace), trace
        assert trace[-1][4] == 'main'
        name = 'php' if 'php' in case else 'apache2'
        assert all(call[2] == url + '/apt.gpg' and call[5].endswith('/keys/sury/' + name + '.gpg') for call in trace), trace
        assert all('/ondrej/' not in request for request in requests), requests
        assert status == 'verified', (case, ref, status)
        if len(trace) == 2:
            assert trace[0][4] == 'main/debug' and trace[0][:4] == trace[1][:4] and trace[0][5:] == trace[1][5:]
    if case == 'bazel':
        if ref == 'ppa':
            assert status == 'no-source' and requests == ['https://bazel.build/bazel-release.pub.gpg']
            continue
        assert requests == ['https://releases.bazel.build/bazel-release.pub.gpg']
        assert (row/'bazel-version').read_text().startswith('bazel ')
    if status == 'empty-archive':
        assert case.startswith('mirror-php') and os.environ['QA_OS'] == '26.04'
        assert 'e3b0c442' in (row/'empty-index').read_text()
    else:
        origin = url
        if status == 'verified-main-only':
            assert case == 'mirror-php-debug' and '404  Not Found' in (row/'apt-initial.log').read_text()
            assert '/main/debug/binary-amd64/Packages' in (row/'apt-initial.log').read_text()
        elif status == 'verified-after-reselection':
            assert case == 'sury-php' and re.search('Hash Sum mismatch|File has unexpected size', (row/'apt.log').read_text())
            managed = (row/'managed-source').read_text()
            matches = [u for u in (url, 'https://ppa.setup-php.com/sury/') if u in managed]
            assert len(matches) == 1
            origin = matches[0]
        elif status != 'verified':
            for name in ('caller.log', 'apt.log', 'download.log'):
                if (row/name).exists(): print((row/name).read_text()[-3000:])
            raise AssertionError((case, ref, status))
        assert origin.rstrip('/') in (row/'uris').read_text()
        assert len((row/'sha256').read_text().split()[0]) == 64
    assert url in source and 'fpr:' in (row/'key').read_text()
    if case.startswith(('apache', 'sury-', 'mirror-')):
        fields = source.split('Components: ')[1].splitlines()[0] if 'Components: ' in source else source.split('] ')[1].split(None, 2)[2]
        components = {'main'} if case.startswith('mirror-') and '-debug' not in case else {'main', 'main/debug'}
        if case == 'sury-php' and os.environ['QA_OS'] in ('22.04', '24.04', '26.04'):
            components = {'main'}
        assert set(fields.split()) == components, source
    if case.startswith(('apache','mirror-apache')):
        assert '15058500A0235D97F5D10063B188E2B695BD4743' in (row/'key').read_text()
    print(ref, case, status, url, flush=True)
