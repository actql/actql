import asyncio
from concurrent.futures import ThreadPoolExecutor
import errno
import os
import signal
import sys
import unittest

from actql_native_embed import OperationError, Reply, Runtime
from actql_native_embed import _native


class InstalledTransport(unittest.TestCase):
    def test_operation_envelope_and_lifetime(self) -> None:
        original = signal.getsignal(signal.SIGUSR2)
        fd_directory = "/proc/self/fd" if sys.platform == "linux" else "/dev/fd"
        before = len(os.listdir(fd_directory))
        with Runtime() as bridge:
            self.assertEqual(bridge.invoke("embed-probe", b""), Reply("reply", b'{"ok":true}'))
            self.assertEqual(bridge.invoke("embed-probe", b"a\x00b\xff"), Reply("chunk", b"a\x00b\xff"))
            with self.assertRaises(OperationError) as caught:
                bridge.invoke("unsupported", b"body")
            self.assertEqual(caught.exception.code, "unknown_operation")
            self.assertEqual(caught.exception.body, b'{"code":"unknown_operation"}')
            with self.assertRaises(OSError) as caught:
                bridge.invoke("embed-probe", b"x" * (16 * 1024 * 1024 + 1))
            self.assertEqual(caught.exception.errno, errno.EMSGSIZE)
            self.assertEqual(signal.getsignal(signal.SIGUSR2), original)
            with self.assertRaises(TypeError):
                _native.submit(b"embed-probe", b"binary name")
            self.check_fork(bridge)
            self.check_taken_capsules()

            async def observe(body: bytes) -> Reply:
                return await bridge.invoke_async("embed-probe", body)

            with ThreadPoolExecutor(max_workers=2) as threads:
                left = threads.submit(lambda: asyncio.run(observe(b"left\x00")))
                right = threads.submit(lambda: asyncio.run(observe(b"right\x00")))
                self.assertEqual(left.result(timeout=10), Reply("chunk", b"left\x00"))
                self.assertEqual(right.result(timeout=10), Reply("chunk", b"right\x00"))

            async def abandon_and_close() -> None:
                waiter = asyncio.create_task(observe(b"x" * (16 * 1024 * 1024)))
                await asyncio.sleep(0)
                waiter.cancel()
                with self.assertRaises(asyncio.CancelledError):
                    await waiter
                self.assertEqual(await observe(b"still available"), Reply("chunk", b"still available"))
                request = _native.submit("embed-probe", b"close drains this")
                close_waiter = asyncio.create_task(bridge.aclose())
                await asyncio.sleep(0)
                close_waiter.cancel()
                with self.assertRaises(asyncio.CancelledError):
                    await close_waiter
                await asyncio.gather(bridge.aclose(), bridge.aclose())
                self.assertEqual(_native.take(request), (2, b"close drains this"))
                with self.assertRaises(OSError) as consumed:
                    _native.take(request)
                self.assertEqual(consumed.exception.errno, errno.EALREADY)

            asyncio.run(abandon_and_close())
        self.assertEqual(signal.getsignal(signal.SIGUSR2), original)
        self.assertEqual(len(os.listdir(fd_directory)), before)
        with self.assertRaises(OSError) as closed:
            bridge.invoke("embed-probe", b"closed")
        self.assertEqual(closed.exception.errno, errno.EPIPE)
        with self.assertRaises(OSError) as restarted:
            Runtime()
        self.assertEqual(restarted.exception.errno, errno.EALREADY)

    def check_taken_capsules(self) -> None:
        body = b"x" * (16 * 1024 * 1024)
        first = _native.submit("embed-probe", body)
        _native.wait(first)
        # Two maximum bodies plus their operation names exceed the input budget.
        # The first reply still occupies its slot when the second is admitted.
        second = _native.submit("embed-probe", body)
        _native.wait(second)
        self.assertEqual(_native.take(first), (2, body))
        self.assertEqual(_native.take(second), (2, body))

        pending = [_native.submit("embed-probe", b"pending") for _ in range(16)]
        for request in pending:
            _native.wait(request)
        with self.assertRaises(OSError) as full:
            _native.submit("embed-probe", body)
        self.assertEqual(full.exception.errno, errno.EBUSY)
        self.assertEqual(_native.take(pending[0]), (2, b"pending"))
        third = _native.submit("embed-probe", body)
        _native.wait(third)
        self.assertEqual(_native.take(third), (2, body))
        for request in (first, second, pending[0]):
            with self.assertRaises(OSError) as consumed:
                _native.take(request)
            self.assertEqual(consumed.exception.errno, errno.EALREADY)
        for request in pending[1:]:
            self.assertEqual(_native.take(request), (2, b"pending"))

    def check_fork(self, bridge: Runtime) -> None:
        child = os.fork()
        if child == 0:
            try:
                bridge.invoke("embed-probe", b"forked")
            except OSError as error:
                os._exit(0 if error.errno == errno.ECHILD else 2)
            os._exit(1)
        self.assertEqual(os.waitpid(child, 0), (child, 0))
        self.assertEqual(bridge.invoke("embed-probe", b"parent"), Reply("chunk", b"parent"))
