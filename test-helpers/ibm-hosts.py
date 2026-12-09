import json
import os
import platform
import socket
import subprocess
import sys
from pathlib import Path

marker = os.environ['IBM_TEST_MARKER']
assert marker.startswith('setup-php-ibm-') and '\n' not in marker
hosts = Path(os.environ['SystemRoot']) / 'System32/drivers/etc/hosts' if os.name == 'nt' else Path('/etc/hosts')
original = hosts.read_bytes()
tag = f'# {marker}'.encode()
if sys.argv[1] == 'block':
    driver = Path('C:/tools/php/clidriver') if os.name == 'nt' else Path('/opt/ibm/clidriver')
    assert not driver.exists(), f'Expected a fresh IBM CLI installation: {driver}'
    assert tag not in original
    hosts.write_bytes(original + f'\n127.0.0.1 public.dhe.ibm.com # {marker}\n::1 public.dhe.ibm.com # {marker}\n'.encode())
elif sys.argv[1] == 'unblock':
    hosts.write_bytes(b''.join(line for line in original.splitlines(keepends=True) if tag not in line))
else:
    raise ValueError(sys.argv[1])
if os.name == 'nt':
    subprocess.run(['ipconfig', '/flushdns'], check=True)
elif platform.system() == 'Darwin':
    subprocess.run(['dscacheutil', '-flushcache'], check=True)
    subprocess.run(['killall', '-HUP', 'mDNSResponder'], check=True)
if sys.argv[1] == 'block':
    addresses = sorted({row[4][0] for row in socket.getaddrinfo('public.dhe.ibm.com', 443)})
    assert addresses and set(addresses) <= {'127.0.0.1', '::1'}, addresses
    Path('evidence').mkdir(exist_ok=True)
    Path('evidence/primary-host-unavailable.json').write_text(json.dumps({'host': 'public.dhe.ibm.com', 'addresses': addresses, 'marker': marker}))
    print('Primary IBM host deliberately unavailable:', addresses)
else:
    assert tag not in hosts.read_bytes()
    print('Removed this job\'s IBM hosts entries')
