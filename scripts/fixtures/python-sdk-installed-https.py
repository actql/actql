"""Exercise the installed SDK's public connection and Result APIs over HTTPS."""
import asyncio
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import importlib.metadata
import json
from pathlib import Path
import runpy
import ssl
import subprocess
import sys
from threading import Thread

import actql_sdk


def verify(version, fixture_path, openssl='openssl'):
    assert importlib.metadata.version('actql-sdk') == version
    assert Path(actql_sdk.__file__).resolve().is_relative_to(Path(sys.prefix).resolve())
    distributions = {value.metadata['Name'] for value in importlib.metadata.distributions()}
    assert {'actql', 'actql-local-runtime'}.isdisjoint(distributions)
    assert not hasattr(actql_sdk.Client, 'open')
    assert not hasattr(actql_sdk.AsyncClient, 'open')

    fixture = runpy.run_path(fixture_path)
    operations = []

    class Host(BaseHTTPRequestHandler):
        def do_POST(self):
            assert self.headers['Authorization'] == 'Bearer fixture-token'
            length = int(self.headers['Content-Length'])
            assert 0 <= length <= 65536
            request = json.loads(self.rfile.read(length))
            operation = self.path.rsplit('/', 1)[-1]
            operations.append(operation)
            if operation == 'connect':
                body = json.dumps(fixture['PROFILE']).encode()
            elif operation == 'submit-intent':
                body = json.dumps(fixture['ready'](request)).encode()
            else:
                assert operation == 'read'
                body = b'{"n":11}\n{"n":22}\n\x1e'
            self.send_response(200)
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    config = Path('tls.cnf')
    config.write_text('[req]\ndistinguished_name=dn\nx509_extensions=ext\n[dn]\n[ext]\n'
                      'subjectAltName=IP:127.0.0.1\n')
    subprocess.run([openssl, 'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1',
                    '-subj', '/CN=ActQL SDK test', '-config', str(config),
                    '-keyout', 'key.pem', '-out', 'cert.pem'],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    server_tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    server_tls.load_cert_chain('cert.pem', 'key.pem')
    client_tls = ssl.create_default_context(cafile='cert.pem')
    expected = [{'n': 11}, {'n': 22}]

    with ThreadingHTTPServer(('127.0.0.1', 0), Host) as server:
        server.socket = server_tls.wrap_socket(server.socket, server_side=True)
        peer = Thread(target=server.serve_forever)
        peer.start()
        endpoint = f'https://127.0.0.1:{server.server_port}'
        try:
            with actql_sdk.Client.connect(endpoint, 'fixture-token', verify=client_tls) as client:
                run = client.start({}, submission_ref=fixture['reference']('sync'))
                assert run.result('answer').all() == expected

            async def read_async():
                async with await actql_sdk.AsyncClient.connect(
                        endpoint, 'fixture-token', verify=client_tls) as client:
                    run = await client.start({}, submission_ref=fixture['reference']('async'))
                    assert await run.result('answer').all() == expected

            asyncio.run(read_async())
        finally:
            server.shutdown()
            peer.join()

    assert operations == ['connect', 'submit-intent', 'read'] * 2
    print(f'actql-sdk {version}: installed synchronous and asynchronous HTTPS Result passed', flush=True)


if __name__ == '__main__':
    verify(*sys.argv[1:])
