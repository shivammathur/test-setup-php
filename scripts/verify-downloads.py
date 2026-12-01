"""Verify standard public ZIP and index URLs against their release manifest."""
import concurrent.futures
import datetime
import hashlib
import json
from pathlib import Path
import tempfile
import urllib.error
import urllib.request
import zipfile

def inspect(item):
    url = item['url']
    result = {'url': url, 'kind': item['kind'], 'expected': item['sha256'], 'passed': False}
    try:
        with urllib.request.urlopen(url, timeout=90) as response, tempfile.TemporaryFile() as stream:
            digest = hashlib.sha256()
            for data in iter(lambda: response.read(1024 * 1024), b''):
                stream.write(data)
                digest.update(data)
            result['sha256'] = digest.hexdigest()
            result['status'] = response.status
            result['lastModified'] = response.headers.get('Last-Modified')
            result['cdnCache'] = response.headers.get('CDN-Cache')
            if result['sha256'] != item['sha256'] or not result['lastModified']:
                return result
            if item['kind'] == 'zip':
                with zipfile.ZipFile(stream) as package:
                    bom = json.loads(package.read('share/sbom/' + item['library'] + '.cdx.json'))
                    result['version'] = bom['metadata']['component']['version']
                    if result['version'] != item['version']:
                        return result
            result['passed'] = True
    except urllib.error.HTTPError as error:
        result.update(status=error.code, cachedAt=error.headers.get('CDN-CachedAt'))
    except (OSError, ValueError, KeyError, zipfile.BadZipFile) as error:
        result['error'] = str(error)
    return result

manifest = json.loads(Path('published-downloads.json').read_text())
with concurrent.futures.ThreadPoolExecutor(5) as pool:
    results = list(pool.map(inspect, manifest))
report = {'verified': datetime.datetime.now(datetime.timezone.utc).isoformat(), 'results': results}
Path('download-results.json').write_text(json.dumps(report, indent=2) + '\n')
for kind in ('zip', 'index'):
    group = [result for result in results if result['kind'] == kind]
    print(kind, sum(result['passed'] for result in group), '/', len(group))
raise SystemExit(0 if all(result['passed'] for result in results) else 1)
