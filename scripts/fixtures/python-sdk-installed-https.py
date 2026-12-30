"""Exercise the installed SDK's public connection and Result APIs over HTTPS."""
import asyncio
from datetime import datetime, timedelta, timezone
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
    for client in (actql_sdk.Client, actql_sdk.AsyncClient):
        assert all(not hasattr(client, name) for name in ('start', 'start_source', 'plan'))

    fixture = runpy.run_path(fixture_path)
    operations = []
    decisions = []
    explanation_refusals = {
        9998: 'RunExplanationEncodingRejected',
        9999: 'RunExplanationReadLimit',
    }
    now = datetime.now(timezone.utc)
    review = fixture['RUN_CHECKPOINT'] | {
        'createdAt': (now - timedelta(minutes=1)).isoformat(timespec='milliseconds').replace('+00:00', 'Z'),
        'expiresAt': (now + timedelta(minutes=1)).isoformat(timespec='milliseconds').replace('+00:00', 'Z'),
    }
    signer = actql_sdk.Signer('fixture-signer', 'reviewer', lambda _: bytes(64),
                              authority_scope_cid=fixture['AUTHORITY'])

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
            elif operation == 'static-explanation':
                body = json.dumps(fixture['STATIC_EXPLANATION']).encode()
            elif operation == 'run-explanation':
                assert request['ref'] == fixture['RUN_REF']
                view = fixture['RUN_EXPLANATION']
                if request['maxNodes'] in explanation_refusals:
                    view = view | {'explanation': {'state': 'refused',
                                                   'code': explanation_refusals[request['maxNodes']]}}
                body = json.dumps(view).encode()
            elif operation == 'checkpoints':
                checkpoint_id = request['checkpointId']
                subject = review['subject']
                if checkpoint_id == 'foreign':
                    subject = subject | {'runDefinitionCid': 'sha256:' + '0' * 64}
                body = json.dumps({'items': [review | {'checkpointId': checkpoint_id, 'subject': subject}]}).encode()
            elif operation == 'resolve':
                item, = request['items']
                signed = json.loads(item['resolutionWire'])
                assert signed['checkpoint_cid'] == review['checkpointCid']
                assert signed['review_projection_cid'] == review['reviewProjectionCid']
                decisions.append(signed['decision'])
                body = json.dumps({'results': [{'checkpointCid': item['checkpointCid'], 'status': 'committed',
                    'decision': signed['decision'], 'resolutionCid': signed['resolution_cid']}]}).encode()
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
            with actql_sdk.Client.connect(endpoint, 'fixture-token', verify=client_tls, signer=signer) as client:
                assert client.explain('SELECT 11 AS n', format='sql').to_dict() == fixture['STATIC_EXPLANATION']
                run = client.run({}, submission_ref=fixture['reference']('sync'))
                assert run.explain().to_dict() == fixture['RUN_EXPLANATION']
                for max_nodes, code in explanation_refusals.items():
                    assert run.explain(max_nodes=max_nodes).to_dict() == fixture['RUN_EXPLANATION'] | {
                        'explanation': {'state': 'refused', 'code': code}}
                try:
                    run.reject('foreign')
                except actql_sdk.ClientError as error:
                    assert error.code == 'CheckpointNotPending'
                else:
                    raise AssertionError('Foreign Checkpoint decision reached the Host')
                assert run.approve('review-sync')['results'][0]['decision'] == 'approved'
                assert run.result('answer').all() == expected

            async def read_async():
                async with await actql_sdk.AsyncClient.connect(
                        endpoint, 'fixture-token', verify=client_tls, signer=signer) as client:
                    assert (await client.explain({})).to_dict() == fixture['STATIC_EXPLANATION']
                    run = await client.run('SELECT 11 AS n', format='sql', submission_ref=fixture['reference']('async'))
                    assert (await run.explain()).to_dict() == fixture['RUN_EXPLANATION']
                    for max_nodes, code in explanation_refusals.items():
                        assert (await run.explain(max_nodes=max_nodes)).to_dict() == fixture['RUN_EXPLANATION'] | {
                            'explanation': {'state': 'refused', 'code': code}}
                    try:
                        await run.approve('foreign')
                    except actql_sdk.ClientError as error:
                        assert error.code == 'CheckpointNotPending'
                    else:
                        raise AssertionError('Foreign Checkpoint decision reached the Host')
                    assert (await run.reject('review-async'))['results'][0]['decision'] == 'rejected'
                    assert await run.result('answer').all() == expected

            asyncio.run(read_async())
        finally:
            server.shutdown()
            peer.join()

    assert operations == ['connect', 'static-explanation', 'submit-intent', *(['run-explanation'] * 3),
                          'checkpoints', 'checkpoints', 'resolve', 'read'] * 2
    assert decisions == ['approved', 'rejected']
    print(f'actql-sdk {version}: installed sync and async HTTPS run, explain, decision and Result passed', flush=True)


if __name__ == '__main__':
    verify(*sys.argv[1:])
