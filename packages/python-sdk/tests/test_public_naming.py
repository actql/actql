"""Direct tests of the Python entry points and their original HTTPS operations."""
import json
import unittest

import httpx

from actql_sdk import AsyncClient, Client, ClientError, get_submission_input
from fixtures import ADMISSION, PROFILE, RUN_EXPLANATION, RUN_REF, STATIC_EXPLANATION, ready, reference


STATIC_SQL = 'SELECT 17 AS id'


class Peer:
    def __init__(self):
        self.requests = []
        self.explanation = RUN_EXPLANATION
        self.denied = False
        self.static_denied = False

    def handle(self, request):
        operation = request.url.path.rsplit('/', 1)[1]
        body = json.loads(request.content)
        self.requests.append((operation, body))
        if operation == 'connect':
            return httpx.Response(200, json=PROFILE)
        if operation == 'static-explanation':
            if self.static_denied:
                return httpx.Response(403, json={'code': 'RunObservationAccessDenied'})
            return httpx.Response(200, json=STATIC_EXPLANATION)
        if operation == 'attach':
            return httpx.Response(200, json=ADMISSION)
        if operation == 'run-explanation':
            if self.denied:
                return httpx.Response(403, json={'code': 'AccountDenied'})
            return httpx.Response(200, json=self.explanation)
        if operation == 'submit-intent':
            return httpx.Response(200, json=ready(body))
        raise AssertionError(operation)


class PublicNamingTests(unittest.IsolatedAsyncioTestCase):
    async def test_async_static_explanation_preserves_the_current_read_refusal(self):
        peer = Peer()
        async with await AsyncClient.connect('https://host.invalid/', 'token',
                transport=httpx.MockTransport(peer.handle)) as client:
            peer.static_denied = True
            with self.assertRaises(ClientError) as failure:
                await client.explain(STATIC_SQL, format='sql')
            self.assertEqual(failure.exception.code, 'RunObservationAccessDenied')
            peer.static_denied = False
            self.assertEqual((await client.explain(STATIC_SQL, format='sql')).to_dict(), STATIC_EXPLANATION)
        self.assertEqual([op for op, _ in peer.requests],
                         ['connect', 'static-explanation', 'static-explanation'])
        self.assertEqual(peer.requests[1][1], peer.requests[2][1])
        self.assertEqual(peer.requests[1][1]['input'], {'format': 'sql', 'text': STATIC_SQL})

    async def test_async_run_and_explain_capture_the_same_typed_input(self):
        peer = Peer()
        async with await AsyncClient.connect('https://host.invalid/', 'token',
                transport=httpx.MockTransport(peer.handle)) as client:
            params = {'n': 1}
            declarations = {'n': {'type': 'number', 'nullable': False}}
            explanation = client.explain('SELECT @n AS n', format='sql',
                                         parameters=params, parameter_declarations=declarations)
            submitted = client.run('SELECT @n AS n', format='sql', parameters=params,
                                   parameter_declarations=declarations, submission_ref=reference())
            params['n'] = 2
            declarations['n']['type'] = 'changed'
            self.assertEqual([op for op, _ in peer.requests], ['connect'])
            self.assertEqual((await explanation).to_dict(), STATIC_EXPLANATION)
            run = await submitted
            self.assertEqual(run.ref, RUN_REF)
            self.assertEqual([op for op, _ in peer.requests],
                             ['connect', 'static-explanation', 'submit-intent'])
            explanation_body = peer.requests[1][1]
            submit_body = peer.requests[2][1]
            for key in ('kind', 'input', 'parameters'):
                self.assertEqual(explanation_body[key], submit_body[key])
            self.assertEqual(submit_body['parameters'], {'n': 1})
            self.assertEqual(submit_body['input']['parameterDeclarations'],
                             {'n': {'type': 'number', 'nullable': False}})
            self.assertEqual(get_submission_input(run)['intentCid'], submit_body['intentCid'])

    async def test_bad_call_shapes_fail_before_credentials_or_transport(self):
        peer = Peer()
        async with await AsyncClient.connect('https://host.invalid/', 'token',
                transport=httpx.MockTransport(peer.handle)) as client:
            for method, args, options in [
                (client.run, ('SELECT 1',), {}),
                (client.run, ({},), {'format': 'sql'}),
                (client.run, ({},), {'parameter_declarations': {}}),
                (client.explain, ({},), {'format': 'aql'}),
                (client.explain, ('SELECT 1',), {'max_depth': 65}),
            ]:
                with self.subTest(method=method.__name__, options=options), self.assertRaises(ClientError):
                    method(*args, **options)
            self.assertEqual([op for op, _ in peer.requests], ['connect'])

    async def test_execution_explain_reads_the_saved_plan_and_attempts_once(self):
        peer = Peer()
        async with await AsyncClient.connect('https://host.invalid/', 'token',
                transport=httpx.MockTransport(peer.handle)) as client:
            run = await client.attach(RUN_REF)
            self.assertEqual((await run.explain(max_nodes=512)).to_dict(), RUN_EXPLANATION)
            operation, body = peer.requests[-1]
            self.assertEqual(operation, 'run-explanation')
            self.assertEqual(body['ref'], RUN_REF)
            self.assertEqual(body['maxNodes'], 512)
            peer.explanation = {key: value for key, value in RUN_EXPLANATION.items() if key != 'plan_view'}
            self.assertEqual((await run.explain()).to_dict(), peer.explanation)
            for code in ('RunExplanationEncodingRejected', 'RunExplanationReadLimit'):
                peer.explanation = RUN_EXPLANATION | {'explanation': {'state': 'refused', 'code': code}}
                self.assertEqual((await run.explain()).to_dict(), peer.explanation)
            peer.explanation = RUN_EXPLANATION | {'explanation': {'state': 'refused', 'code': 'AccountDenied'}}
            with self.assertRaises(ClientError) as failure:
                await run.explain()
            self.assertEqual(failure.exception.code, 'InvalidHostRunExplanation')
            peer.explanation = RUN_EXPLANATION | {'run_ref': RUN_REF | {'runDefinitionCid': 'sha256:' + '0' * 64}}
            with self.assertRaises(ClientError) as failure:
                await run.explain()
            self.assertEqual(failure.exception.code, 'InvalidHostRunExplanation')
            peer.denied = True
            with self.assertRaises(ClientError) as failure:
                await run.explain()
            self.assertEqual(failure.exception.code, 'AccountDenied')
            self.assertEqual([op for op, _ in peer.requests],
                             ['connect', 'attach'] + ['run-explanation'] * 7)


class SyncPublicNamingTests(unittest.TestCase):
    def test_sync_static_explanation_preserves_the_current_read_refusal(self):
        peer = Peer()
        with Client.connect('https://host.invalid/', 'token',
                transport=httpx.MockTransport(peer.handle)) as client:
            peer.static_denied = True
            with self.assertRaises(ClientError) as failure:
                client.explain(STATIC_SQL, format='sql')
            self.assertEqual(failure.exception.code, 'RunObservationAccessDenied')
            peer.static_denied = False
            self.assertEqual(client.explain(STATIC_SQL, format='sql').to_dict(), STATIC_EXPLANATION)
        self.assertEqual([op for op, _ in peer.requests],
                         ['connect', 'static-explanation', 'static-explanation'])
        self.assertEqual(peer.requests[1][1], peer.requests[2][1])
        self.assertEqual(peer.requests[1][1]['input'], {'format': 'sql', 'text': STATIC_SQL})

    def test_sync_program_run_and_static_explanation(self):
        peer = Peer()
        with Client.connect('https://host.invalid/', 'token',
                transport=httpx.MockTransport(peer.handle)) as client:
            self.assertEqual(client.explain({}).to_dict(), STATIC_EXPLANATION)
            run = client.run({}, stop_before='commit')
            self.assertEqual(run.ref, RUN_REF)
            self.assertEqual(run.explain().to_dict(), RUN_EXPLANATION)
            self.assertEqual(client.explain('FROM accounts').to_dict(), STATIC_EXPLANATION)
        self.assertEqual([op for op, _ in peer.requests],
                         ['connect', 'static-explanation', 'submit-intent', 'run-explanation', 'static-explanation'])
        self.assertEqual(peer.requests[1][1]['kind'], 'program')
        self.assertEqual(peer.requests[2][1]['stopBefore'], 'commit')
        self.assertEqual(peer.requests[4][1]['input']['format'], 'aql-text')
