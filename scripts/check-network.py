"""Validate exact curl/PHP artifacts against isolated loopback services."""
import argparse
import base64
import datetime
import gzip
import hashlib
import hmac
import http.server
import io
import ipaddress
import json
import socket
import socketserver
import ssl
import stat
import subprocess
import tempfile
import threading
from pathlib import Path

import brotli
import h2.config
import h2.connection
import h2.events
import paramiko
import zstandard
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID
from impacket import ntlm

parser = argparse.ArgumentParser()
target = parser.add_mutually_exclusive_group(required=True)
target.add_argument('--curl')
target.add_argument('--php')
parser.add_argument('--ini')
parser.add_argument('--expect-ntlm', choices=['true', 'false'], default='true')
parser.add_argument('--report', required=True)
args = parser.parse_args()
PAYLOAD = b'curl 8.24.0 network compatibility\n' * 200
CHALLENGE = b'curl8240'
PASSWORD = 'curltest'
results = []
servers = []
auth_successes = []


def make_cert(root, name, sans):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    now = datetime.datetime.now(datetime.timezone.utc)
    subject = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, 'localhost')])
    builder = (x509.CertificateBuilder().subject_name(subject).issuer_name(subject)
               .public_key(key.public_key()).serial_number(x509.random_serial_number())
               .not_valid_before(now - datetime.timedelta(minutes=5))
               .not_valid_after(now + datetime.timedelta(days=1))
               .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True))
    if sans:
        builder = builder.add_extension(x509.SubjectAlternativeName(sans), critical=False)
    cert = builder.sign(key, hashes.SHA256())
    certpath, keypath = root / f'{name}.pem', root / f'{name}.key'
    certpath.write_bytes(cert.public_bytes(serialization.Encoding.PEM))
    keypath.write_bytes(key.private_bytes(serialization.Encoding.PEM,
                       serialization.PrivateFormat.TraditionalOpenSSL, serialization.NoEncryption()))
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(certpath, keypath)
    return certpath, context


def type2():
    av = ntlm.AV_PAIRS()
    av[ntlm.NTLMSSP_AV_HOSTNAME] = 'localhost'.encode('utf-16le')
    av[ntlm.NTLMSSP_AV_DOMAINNAME] = 'WINLIBS'.encode('utf-16le')
    challenge = ntlm.NTLMAuthChallenge()
    challenge['flags'] = (ntlm.NTLMSSP_NEGOTIATE_UNICODE | ntlm.NTLMSSP_NEGOTIATE_NTLM |
                          ntlm.NTLMSSP_NEGOTIATE_TARGET_INFO | ntlm.NTLMSSP_REQUEST_TARGET |
                          ntlm.NTLMSSP_NEGOTIATE_EXTENDED_SESSIONSECURITY |
                          ntlm.NTLMSSP_NEGOTIATE_128 | ntlm.NTLMSSP_NEGOTIATE_56)
    challenge['challenge'] = CHALLENGE
    challenge['domain_name'] = 'WINLIBS'.encode('utf-16le')
    challenge['domain_offset'] = 48
    challenge['TargetInfoFields'] = av.getData()
    challenge['TargetInfoFields_offset'] = 48 + len(challenge['domain_name'])
    challenge['Version'] = b''
    return challenge.getData()


def valid_type3(token):
    response = ntlm.NTLMAuthChallengeResponse()
    response.fromString(token)
    user = response['user_name'].decode('utf-16le')
    domain = response['domain_name'].decode('utf-16le')
    proof = response['ntlm']
    if user != 'curltest' or len(proof) <= 24:
        return False
    key = ntlm.NTOWFv2(user, PASSWORD, domain)
    expected = hmac.new(key, CHALLENGE + proof[16:], hashlib.md5).digest()
    return hmac.compare_digest(expected, proof[:16])


class HTTP(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *unused):
        pass

    def handle(self):
        try:
            super().handle()
        except (ConnectionResetError, BrokenPipeError):
            pass

    def answer(self, code, body=b'', headers=None):
        self.send_response(code)
        self.send_header('Content-Length', str(len(body)))
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.server.auth:
            proxy = self.server.auth == 'proxy'
            header = 'Proxy-Authorization' if proxy else 'Authorization'
            challenge_header = 'Proxy-Authenticate' if proxy else 'WWW-Authenticate'
            code = 407 if proxy else 401
            value = self.headers.get(header, '')
            if not value.startswith('NTLM '):
                self.answer(code, headers={challenge_header: 'NTLM'})
                return
            token = base64.b64decode(value[5:])
            message_type = int.from_bytes(token[8:12], 'little')
            if message_type == 1:
                self.ntlm_challenged = True
                self.answer(code, headers={challenge_header: 'NTLM ' + base64.b64encode(type2()).decode()})
                return
            if message_type != 3 or not getattr(self, 'ntlm_challenged', False) or not valid_type3(token):
                self.answer(code)
                return
            auth_successes.append(self.server.auth)
        encoding = self.path.rsplit('/', 1)[-1]
        compressed = {'gzip': lambda: gzip.compress(PAYLOAD),
                      'br': lambda: brotli.compress(PAYLOAD),
                      'zstd': lambda: zstandard.ZstdCompressor().compress(PAYLOAD)}
        if encoding in compressed:
            self.answer(200, compressed[encoding](), {'Content-Encoding': encoding})
        else:
            self.answer(200, PAYLOAD)


def serve_http(context=None, auth=None):
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), HTTP)
    server.auth = auth
    server.daemon_threads = True
    if context:
        server.socket = context.wrap_socket(server.socket, server_side=True)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    servers.append(server)
    return server.server_port


class H2(socketserver.BaseRequestHandler):
    def handle(self):
        try:
            with self.server.context.wrap_socket(self.request, server_side=True) as sock:
                conn = h2.connection.H2Connection(config=h2.config.H2Configuration(client_side=False))
                conn.initiate_connection()
                sock.sendall(conn.data_to_send())
                while True:
                    data = sock.recv(65535)
                    if not data:
                        break
                    for event in conn.receive_data(data):
                        if isinstance(event, h2.events.StreamEnded):
                            conn.send_headers(event.stream_id, [(':status', '200'), ('content-length', str(len(PAYLOAD)))])
                            conn.send_data(event.stream_id, PAYLOAD, end_stream=True)
                    sock.sendall(conn.data_to_send())
        except (OSError, ssl.SSLError):
            pass


class SSHAuth(paramiko.ServerInterface):
    def check_auth_password(self, username, password):
        return paramiko.AUTH_SUCCESSFUL if (username, password) == ('curltest', PASSWORD) else paramiko.AUTH_FAILED

    def get_allowed_auths(self, username):
        return 'password'

    def check_channel_request(self, kind, chanid):
        return paramiko.OPEN_SUCCEEDED if kind == 'session' else paramiko.OPEN_FAILED_ADMINISTRATIVELY_PROHIBITED


class SFTP(paramiko.SFTPServerInterface):
    def stat(self, path):
        attributes = paramiko.SFTPAttributes()
        attributes.st_size = len(PAYLOAD)
        attributes.st_mode = stat.S_IFREG | 0o644
        return attributes

    lstat = stat

    def open(self, path, flags, attr):
        handle = paramiko.SFTPHandle(flags)
        handle.readfile = io.BytesIO(PAYLOAD)
        return handle


class SSH(socketserver.BaseRequestHandler):
    def handle(self):
        transport = paramiko.Transport(self.request)
        try:
            transport.add_server_key(self.server.key)
            transport.set_subsystem_handler('sftp', paramiko.SFTPServer, SFTP)
            transport.start_server(server=SSHAuth())
            while transport.is_active():
                transport.join(0.2)
        except (paramiko.SSHException, OSError, EOFError):
            pass
        finally:
            transport.close()


def serve_socket(handler, **properties):
    server = socketserver.ThreadingTCPServer(('127.0.0.1', 0), handler)
    server.daemon_threads = True
    for key, value in properties.items():
        setattr(server, key, value)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    servers.append(server)
    return server.server_address[1]


def transfer(name, url, expected_code=0, **options):
    request = {'url': url, **options}
    if args.php:
        proc = subprocess.run([args.php, '-c', args.ini,
            str(Path(__file__).resolve().parents[1] / 'tests/network-client.php'), json.dumps(request)],
            capture_output=True, timeout=30)
        if proc.returncode:
            raise AssertionError(proc.stderr.decode(errors='replace'))
        result = json.loads(proc.stdout)
        body = base64.b64decode(result['body'])
        code = result['code']
        error = result['error']
        http2_ok = not options.get('http2') or result['http_version'] == 3
    else:
        command = [args.curl, '--silent', '--show-error', '--fail', '--max-time', '15', '--compressed', '--noproxy', '*']
        for option, flag in [('ca', '--cacert'), ('user', '--user'), ('pin', '--hostpubsha256')]:
            if option in options:
                command += [flag, options[option]]
        if options.get('ntlm'):
            command += ['--ntlm']
        if options.get('proxy'):
            command += ['--noproxy', '', '--proxy', options['proxy'], '--proxy-ntlm', '--proxy-user', options['proxy_user']]
        if options.get('http2'):
            command += ['--http2', '--write-out', '\n%{http_version}']
        proc = subprocess.run(command + [url], capture_output=True, timeout=30)
        code, error, body = proc.returncode, proc.stderr.decode(errors='replace'), proc.stdout
        http2_ok = True
        if options.get('http2') and not code:
            body, version = body.rsplit(b'\n', 1)
            http2_ok = version == b'2'
    passed = code == expected_code and (code != 0 or body == PAYLOAD) and http2_ok
    row = {'test': name, 'passed': passed, 'code': code, 'expected_code': expected_code, 'error': error, 'bytes': len(body)}
    results.append(row)
    print(json.dumps(row), flush=True)


try:
    with tempfile.TemporaryDirectory(prefix='curl-network-') as temporary:
        root = Path(temporary)
        ca, tls = make_cert(root, 'san', [x509.DNSName('localhost'), x509.IPAddress(ipaddress.ip_address('127.0.0.1'))])
        cn_ca, cn_tls = make_cert(root, 'cn-only', None)
        wrong_ca, wrong_tls = make_cert(root, 'wrong-name', [x509.DNSName('wrong.invalid')])
        http_port = serve_http()
        https = serve_http(tls)
        cn = serve_http(cn_tls)
        wrong = serve_http(wrong_tls)
        origin = serve_http(auth='origin')
        secure_origin = serve_http(tls, auth='origin-https')
        proxy = serve_http(auth='proxy')
        _, h2_tls = make_cert(root, 'h2', [x509.DNSName('localhost')])
        h2_tls.set_alpn_protocols(['h2'])
        http2 = serve_socket(H2, context=h2_tls)
        key = paramiko.RSAKey.generate(2048)
        ssh = serve_socket(SSH, key=key)
        pin = base64.b64encode(hashlib.sha256(key.asbytes()).digest()).decode()
        transfer('http', f'http://127.0.0.1:{http_port}/')
        for encoding in ('gzip', 'br', 'zstd'):
            transfer(f'compression-{encoding}', f'http://127.0.0.1:{http_port}/{encoding}')
        transfer('https-san', f'https://localhost:{https}/', ca=str(ca))
        transfer('https-cn-only-rejected', f'https://localhost:{cn}/', 60, ca=str(cn_ca))
        transfer('https-wrong-name-rejected', f'https://localhost:{wrong}/', 60, ca=str(wrong_ca))
        transfer('http2-alpn', f'https://localhost:{http2}/', ca=str(root / 'h2.pem'), http2=True)
        ntlm_enabled = args.expect_ntlm == 'true'
        unavailable = 4 if args.php else 2
        success_code = 0 if ntlm_enabled else unavailable
        bad_password_code = 22 if ntlm_enabled else unavailable
        transfer('ntlm-origin', f'http://127.0.0.1:{origin}/', success_code, user='WINLIBS\\curltest:curltest', ntlm=True)
        transfer('ntlm-https', f'https://localhost:{secure_origin}/', success_code, ca=str(ca), user='WINLIBS\\curltest:curltest', ntlm=True)
        transfer('ntlm-origin-bad-password', f'http://127.0.0.1:{origin}/', bad_password_code, user='WINLIBS\\curltest:wrong', ntlm=True)
        transfer('ntlm-proxy', 'http://target.invalid/resource', success_code, proxy=f'http://127.0.0.1:{proxy}', proxy_user='WINLIBS\\curltest:curltest')
        transfer('ntlm-proxy-bad-password', 'http://target.invalid/resource', bad_password_code, proxy=f'http://127.0.0.1:{proxy}', proxy_user='WINLIBS\\curltest:wrong')
        transfer('sftp-pinned-key', f'sftp://127.0.0.1:{ssh}/payload', user='curltest:curltest', pin=pin)
        transfer('sftp-bad-password', f'sftp://127.0.0.1:{ssh}/payload', 67, user='curltest:wrong', pin=pin)
        expected_auth = ['origin', 'origin-https', 'proxy'] if ntlm_enabled else []
        if sorted(auth_successes) != expected_auth:
            raise AssertionError(f'NTLM proof validation mismatch: {auth_successes}')
finally:
    for server in servers:
        server.shutdown()
        server.server_close()
    Path(args.report).parent.mkdir(parents=True, exist_ok=True)
    Path(args.report).write_text(json.dumps({'results': results, 'ntlm_validated': auth_successes, 'expected_ntlm': args.expect_ntlm == 'true'}, indent=2))
if len(results) != 15 or not all(row['passed'] for row in results):
    raise SystemExit(1)
