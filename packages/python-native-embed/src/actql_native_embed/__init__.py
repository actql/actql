"""Private Python binding for the Native embedding prototype."""

import asyncio
import json
from dataclasses import dataclass
from typing import Literal

from . import _native


@dataclass(frozen=True)
class Reply:
    kind: Literal["reply", "chunk"]
    body: bytes


class OperationError(Exception):
    def __init__(self, body: bytes) -> None:
        self.body = body
        self.code: str = json.loads(body)["code"]
        super().__init__(self.code)


def _reply(packet: tuple[int, bytes]) -> Reply:
    kind, body = packet
    if kind == 1:
        return Reply("reply", body)
    if kind == 2:
        return Reply("chunk", body)
    if kind == 3:
        raise OperationError(body)
    raise RuntimeError("Invalid native completion kind")


def _observe_close(closing: asyncio.Future[None]) -> None:
    # A later explicit close can observe any native failure after this waiter leaves.
    if not closing.cancelled():
        closing.exception()


class Runtime:
    """The single owner thread for the lifetime of this Python process."""

    def __init__(self) -> None:
        _native.start()

    def invoke(self, name: str, body: bytes) -> Reply:
        request = _native.submit(name, body)
        try:
            _native.wait(request)
            return _reply(_native.take(request))
        finally:
            del request

    async def invoke_async(self, name: str, body: bytes) -> Reply:
        loop = asyncio.get_running_loop()
        ready = loop.create_future()
        request = _native.submit(name, body)
        try:
            fd = _native.fileno(request)

            def complete() -> None:
                loop.remove_reader(fd)
                if not ready.done():
                    ready.set_result(None)

            loop.add_reader(fd, complete)
            try:
                await ready
                return _reply(_native.take(request))
            finally:
                loop.remove_reader(fd)
        finally:
            del request

    def close(self) -> None:
        _native.close()

    async def aclose(self) -> None:
        closing = asyncio.get_running_loop().run_in_executor(None, _native.close)
        try:
            await asyncio.shield(closing)
        except asyncio.CancelledError:
            closing.add_done_callback(_observe_close)
            raise

    def __enter__(self) -> "Runtime":
        return self

    def __exit__(self, *exc: object) -> None:
        self.close()

    async def __aenter__(self) -> "Runtime":
        return self

    async def __aexit__(self, *exc: object) -> None:
        await self.aclose()
