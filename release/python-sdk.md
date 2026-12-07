# Fixed Python SDK release verification

The PyPI target selects `actql-sdk`. For `release.mjs freeze`, use the
`python-wheels` cohort kind and point at the original `python-sdk` Release
candidate artifact directory. It contains the original `acceptance.json` and
exactly one `actql_sdk-<version>-py3-none-any.whl`. Freeze checks the source
SHA, projected PEP 440 version, original wheel SHA-256, archive members,
RECORD, public types and project dependencies. The fixed set keeps the
wheel and receipt bytes. Review evidence and approval are separate.

## Fixed public consumer acceptance

Run the following from the release validator checkout for each selected
consumer platform. Linux x64 and Darwin arm64 use the same fixed set digest
and wheel SHA-256.

```sh
node scripts/test-python-release-install.mjs \
  /absolute/fixed/release-set "$ACTQL_RELEASE_SET_SHA256" python \
  /absolute/selected/python /absolute/new/external-consumer

node scripts/test-python-release-install.mjs \
  /absolute/fixed/release-set "$ACTQL_RELEASE_SET_SHA256" python \
  /absolute/selected/python /absolute/other/new/external-consumer \
  --uv /absolute/selected/uv
```

`python` is the selected target ID. The consumer directory must be new and
outside the checkout and the fixed set. Select an interpreter for the
actual consumer platform. The installed HTTPS fixture uses
`/usr/bin/openssl` to generate a local certificate.

The launcher checks anonymous PyPI metadata and the actual remote wheel bytes
before and after installation. Only the exact `actql-sdk` version is requested
from the official index. pip and uv use fresh environments, binary-only
resolution and isolated configuration. The retained pip report or uv lock
must bind the selected public wheel filename, version and hash. uv's lock
records resolution. The installed payload audit checks bytes, modes, RECORD
and package roots before and after the synchronous and asynchronous HTTPS
Result fixture. It runs without Node, npm or the ActQL CLI on the consumer
PATH. The fixture uses a loopback test server.

## Exact-byte Python publication protocol

```sh
node scripts/release.mjs python-publish-plan \
  /absolute/reviewed/release-set "$ACTQL_RELEASE_SET_SHA256" python \
  /absolute/verifier/python "$FULL_PYPA_ACTION_COMMIT"
```

The plan selects one protected `actql-sdk` project job and reports execution
as unavailable. The execution owner must independently approve the reviewed
fixed set and verify its evidence, permission and exclusive executor. The
project protocol rechecks the original wheel, records its intent and observes
public bytes. It retains the action's raw attestation separately from the
terminal result and the public-byte confirmation. A lost terminal reply
remains unknown. Same-byte recovery requires the original execution scope
and a fresh registry observation.
