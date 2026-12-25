"""Exercise original build, cache hits, input changes, and corrupt restores."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from scripts import native_dependency_cache as cache


class NativeDependencyCacheTest(unittest.TestCase):
    def test_reuse_distinct_inputs_and_corruption(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            shared = root / 'cache'
            inputs = {'openssl': '3.6.2', 'configure': ['no-shared'], 'optimization': '-O2'}
            builds = []

            def prepare(selected):
                output = root / f'use-{len(list(root.glob("use-*")))}'
                if not cache.restore(shared, selected, output):
                    builds.append(selected)
                    output.mkdir()
                    (output / 'libcrypto.a').write_bytes(b'component')
                    (output / 'LICENSE.txt').write_text('license')
                    cache.save(shared, selected, output)
                self.assertEqual((output / 'libcrypto.a').read_bytes(), b'component')
                self.assertEqual((output / 'LICENSE.txt').read_text(), 'license')

            prepare(inputs)
            prepare(dict(reversed(list(inputs.items()))))
            self.assertEqual(builds, [inputs])
            revised = {**inputs, 'openssl': '3.6.3'}
            configured = {**inputs, 'configure': ['no-shared', 'no-tests']}
            prepare(revised)
            prepare(configured)
            self.assertEqual(builds, [inputs, revised, configured])
            entry = shared / cache.input_key(inputs)
            (entry / 'artifacts/libcrypto.a').write_bytes(b'corrupted')
            prepare(inputs)
            prepare(inputs)
            self.assertEqual(builds, [inputs, revised, configured, inputs])
            self.assertFalse(any(shared.glob('.native-dependency-*')))

    def test_partial_or_aliased_output_never_reaches_consumer(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            shared = root / 'cache'
            selected = {'component': 'curl'}
            built = root / 'build'
            built.mkdir()
            (built / 'libcurl').write_bytes(b'original')
            key = cache.save(shared, selected, built)
            retained = shared / key / 'artifacts/libcurl'
            retained.unlink()
            retained.symlink_to(built / 'libcurl')
            consumer = root / 'consumer'
            self.assertFalse(cache.restore(shared, selected, consumer))
            self.assertFalse(consumer.exists())


if __name__ == '__main__':
    unittest.main()
