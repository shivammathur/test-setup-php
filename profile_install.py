"""Measure each phase of php-ubuntu install.sh without counting concurrent work twice."""
from pathlib import Path
import re
import sys


def read_profile(prefix):
    trace = Path(str(prefix) + '.trace').read_text()
    initial, finish = map(float, Path(str(prefix) + '.time').read_text().split())
    commands = sorted((float(t), fn, c) for t, fn, c in re.findall(
        r'^\++(\d+\.\d+) ([^: ]+):\d+: (.+)$', trace, re.M))

    def at(cmd, fn=None, default=None):
        return next((t for t, f, c in commands if c.startswith(cmd) and (not fn or f == fn)), default)

    prepare = at('sudo cp /var/lib/dpkg/status ')
    download = at('sudo curl ', default=prepare)
    extract = at('sudo tar ')
    merge = at('sudo LC_ALL=')
    links = at('fix_alternatives', 'main')
    after = min(links, merge, at('merge_pid=', default=finish), at('merge_status', 'main', finish))
    fpm = at('fix_service', 'main')
    redis = at('fix_redis_linking', 'main', finish)
    phases = [initial, download, prepare, extract, after, links, fpm, redis, finish]
    keys = ['startup', 'transfer', 'prepare', 'extract', 'before_links', 'links', 'fpm_and_apt', 'redis']
    metrics = {k: round(b - a, 6) for k, a, b in zip(keys, phases, phases[1:])}
    metrics['total'] = round(finish - initial, 6)
    metrics['after_transfer'] = round(finish - prepare, 6)
    metrics['after_extraction'] = round(finish - after, 6)
    metrics['python_elapsed'] = round(at('sudo mv /var/lib/dpkg/status-orig') - merge, 6)
    metrics['service_reload'] = 'sudo systemctl daemon-reload' in trace
    metrics['apt_update'] = 'sudo apt-get update' in trace
    metrics['apt_repair'] = 'sudo apt --fix-broken' in trace
    metrics['attempts'] = trace.count('sudo curl ')
    return metrics


if __name__ == '__main__':
    print('Installer timings, subtotals and Python elapsed time in milliseconds')
    for key, value in read_profile(sys.argv[1]).items():
        print(f'{key:22s} {value*1000:8.2f} ms' if type(value) is float else f'{key:22s} {value}')
