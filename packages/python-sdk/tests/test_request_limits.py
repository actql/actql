"""Existing request boundaries at both sides of each generated ceiling."""
import unittest

from actql_sdk import _wire as wire
from fixtures import ADMISSION, SELECTED


class RequestLimitTests(unittest.TestCase):
    def test_checkpoint_requests(self):
        page = {'connection': SELECTED, 'after': 'x' * 512, 'limit': 100}
        self.assertTrue(wire.valid_body('checkpoints', page))
        self.assertFalse(wire.valid_body('checkpoints', page | {'after': page['after'] + 'x'}))
        self.assertFalse(wire.valid_body('checkpoints', page | {'limit': 101}))

        review = {'connection': SELECTED, 'checkpointCid': 'sha256:' + 'a' * 64, 'maxBytes': 1048576}
        self.assertTrue(wire.valid_body('checkpoint-review', review))
        self.assertFalse(wire.valid_body('checkpoint-review', review | {'maxBytes': 1048577}))

        items = [{'checkpointCid': f'sha256:{index:064x}', 'resolutionWire': '{}', 'approvalEvidenceWire': ''}
                 for index in range(17)]
        self.assertTrue(wire.valid_body('resolve', {'connection': SELECTED, 'items': items[:16]}))
        self.assertFalse(wire.valid_body('resolve', {'connection': SELECTED, 'items': items}))

    def test_result_description(self):
        body = {'connection': SELECTED, 'ref': ADMISSION['ref'], 'resultName': 'answer',
                'attemptId': 'observed', 'format': 'json', 'maxWireBytes': 1048576, 'maxNodes': 10000, 'maxDepth': 64}
        self.assertTrue(wire.valid_body('result-describe', body))
        for name in ('maxWireBytes', 'maxNodes', 'maxDepth'):
            self.assertFalse(wire.valid_body('result-describe', body | {name: body[name] + 1}))


class CheckpointReplyTests(unittest.IsolatedAsyncioTestCase):
    async def test_next_cursor_uses_the_same_limit_as_the_request(self):
        import httpx
        from actql_sdk import AsyncClient, ClientError
        from fixtures import PROFILE

        requests = []
        next_cursor = 'x' * 512

        def handler(request):
            operation = request.url.path.rsplit('/', 1)[1]
            requests.append(operation)
            if operation == 'connect':
                return httpx.Response(200, json=PROFILE)
            return httpx.Response(200, json={'items': [], 'next': next_cursor})

        async with await AsyncClient.connect('https://host.invalid/', 'fixture-token',
                                             transport=httpx.MockTransport(handler)) as client:
            page = await client.checkpoints(after=next_cursor, limit=100)
            self.assertEqual(page['next'], next_cursor)
            next_cursor += 'x'
            with self.assertRaises(ClientError) as error:
                await client.checkpoints(after=next_cursor[:-1], limit=100)
            self.assertEqual(error.exception.code, 'InvalidHostCheckpointPage')
            with self.assertRaises(ClientError):
                await client.checkpoints(after=next_cursor, limit=100)
        self.assertEqual(requests, ['connect', 'checkpoints', 'checkpoints'])
