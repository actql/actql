"""Closed physical mutation decoding only."""
from struct import pack
import unittest

from actql_sdk._local_storage import ByteWrite, LocalByteStore, _decode_journal_mutations


def packet(rows, replay):
    return bytearray(pack('<II', len(rows), replay) + b''.join(
        pack('<IIIq', len(namespace), len(key), len(body), revision) + namespace + key + body
        for namespace, key, revision, body in rows))


class SDKTerminalPlanTests(unittest.TestCase):
    def rows(self):
        return [
            (b'publication_contract', b'first', -1, 'opaque e\u0301\r\n'.encode()),
            (b'publication_contract', b'second', -1, b'\xff\x00'),
            (b'delivery_record_head', b'third', 0, b'opaque successor'),
        ]

    def test_original_rows_preserve_binary_body_and_signed_predecessor(self):
        rows = self.rows()
        group = _decode_journal_mutations(packet(rows, 2))
        self.assertEqual(group.writes, tuple(
            ByteWrite(LocalByteStore.namespaced_key(namespace.decode(), key.decode()),
                      None if revision == -1 else revision, body)
            for namespace, key, revision, body in rows))
        self.assertEqual(group.replay_key, group.writes[2].key)
        namespace, key, _, body = rows[-1]
        generation = 2**53 + 1
        group = _decode_journal_mutations(packet([*rows[:-1], (namespace, key, generation, body)], 2))
        self.assertEqual(group.writes[-1].expected_generation, generation)

    def test_truncated_duplicate_oversize_and_trailing_bytes_are_not_proposals(self):
        rows = self.rows()
        last = rows[-1]
        variants = (
            packet(rows, 2)[:-1],
            packet(rows, 2) + b'extra',
            packet(rows, 3),
            packet([rows[0], rows[0]], 0),
            packet([(b'probe', b'key', -1, b'x'*65537)], 0),
            packet([*rows[:-1], (*last[:2], -2, last[-1])], 2),
            packet([*rows[:-1], (*last[:2], 2**63 - 1, last[-1])], 2),
            packet([(b'probe', b'\xff', -1, b'valid')], 0),
        )
        for current in variants:
            with self.subTest(wire_bytes=len(current)), self.assertRaises(ValueError):
                _decode_journal_mutations(current)
