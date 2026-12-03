# Python Native embedding prototype

This private package exercises the pinned MoonBit Native runtime from CPython on
Darwin arm64 and Linux x86-64. It is independent of `actql-sdk` and its Wasm
runtime. Build a wheel from the ActQL checkout with the repository's pinned
MoonBit toolchain in `MOON_HOME` and SQLite development headers for the build
platform.

```sh
python -m pip wheel --no-deps packages/python-native-embed -w /tmp/actql-embed-wheel
```

The build copies the toolchain's runtime to a temporary directory and applies
`moonbit-rc1-embed-posix.patch` with `MOONBIT_EMBED_POSIX`. The patched archive is
private to the extension. The build leaves the selected installation and CLI
artifacts untouched. Wheels are CPython-version and platform specific.

`Runtime.invoke` and `Runtime.invoke_async` submit an operation name and opaque
body to the same owner loop. The private `embed-probe` operation lends the body
to a C SQLite worker and verifies that an empty body returns a JSON reply and
nonempty bytes return a chunk. Unknown operation names return a structured
error. The only transfers of SQLite data are copies. Each native completion is
consumed once, and Python owns its bytes after the native buffer is released.

The module admits one owner lifetime per process, with calls from synchronous
and selector-based Python event loops. It refuses reuse in a fork child or a
secondary interpreter. An asyncio cancellation leaves the wait and releases its
request reference. Admitted SQLite work retains its own reference until it
finishes. `close` drains admitted work and joins the threads. If a thread join
fails, later closes report the same failure and retain native cleanup ownership.
Cancelling `aclose` leaves its scheduled native close running. The probe performs a read-only SQLite query. It makes no claim about cancelling
ActQL Runs or committing product writes.

Install the wheel into a fresh interpreter and run `python -I -m unittest
discover -s /path/to/packages/python-native-embed/tests -v` there to exercise
both bindings.
