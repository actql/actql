"""Use only the installed public Python SDK against the actual Native test Host."""
import argparse
import asyncio
import importlib.metadata
import json
from pathlib import Path
import ssl
import sys

from actql_sdk import AsyncClient, Client
import actql_sdk


class IdRow:
    @staticmethod
    def validate_python(row, *, strict):
        assert strict is True
        assert type(row) is dict and list(row) == ['id'] and type(row['id']) is int
        return row


def submit(endpoint, token, tls):
    with Client.connect(endpoint, token, verify=tls, durability='durable') as client:
        run = client.start_source('SELECT 41 AS id UNION ALL SELECT 42 AS id ORDER BY id',
                                  format='sql', request_id='python-native-python-submit')
        assert run.wait().status == 'succeeded'
        return dict(run.ref)


async def observe(endpoint, token, tls, ref):
    async with await AsyncClient.connect(endpoint, token, verify=tls, durability='durable') as client:
        run = await client.attach(ref)
        assert dict(run.ref) == ref
        assert (await run.status()).status == 'succeeded'
        return await run.result('main').all(schema=IdRow)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('operation', choices=['submit', 'observe'])
    parser.add_argument('version')
    parser.add_argument('endpoint')
    parser.add_argument('certificate', type=Path)
    parser.add_argument('key', type=Path)
    parser.add_argument('token_file', type=Path)
    parser.add_argument('reference', type=Path, nargs='?')
    args = parser.parse_args()
    assert importlib.metadata.version('actql-sdk') == args.version
    assert Path(actql_sdk.__file__).resolve().is_relative_to(Path(sys.prefix).resolve())
    assert {'actql', 'actql-local-runtime'}.isdisjoint(
        distribution.metadata['Name'] for distribution in importlib.metadata.distributions())
    tls = ssl.create_default_context(cafile=args.certificate)
    tls.load_cert_chain(args.certificate, args.key)
    token = args.token_file.read_text().strip()
    if args.operation == 'submit':
        assert args.reference is None
        print(json.dumps(submit(args.endpoint, token, tls)))
    else:
        assert args.reference is not None
        ref = json.loads(args.reference.read_text())
        print(json.dumps(asyncio.run(observe(args.endpoint, token, tls, ref))))


if __name__ == '__main__':
    main()
