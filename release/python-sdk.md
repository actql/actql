# Fixed Python SDK release verification

The PyPI target selects `actql-sdk` for Linux x64 and Darwin arm64. For
`release.mjs freeze`, supply the `python-wheels` descriptor with the
selection directory, independently retained `pairSha256` and paths to the
two original Actions ZIPs from a dispatched Release candidate run:

```json
{
  "targetId": "python",
  "kind": "python-wheels",
  "directory": "/absolute/selection",
  "pairSha256": "<sha256 of python-sdk-candidate.json>",
  "producerArchives": {
    "linux-x64": "/absolute/linux.zip",
    "darwin-arm64": "/absolute/darwin.zip"
  }
}
```

`python-sdk-candidate.json` contains `repository` (`actql/actql`),
`sourceSha`, `packageVersion` (the projected PEP 440 version), `runId`,
`attempt`, and two `producers` records in Linux, Darwin order. Each entry
names its `platform`, numeric `jobId` and `artifactId`, and
`archiveSha256` (64 hex characters). Obtain and retain these identities
from the selected Release candidate run before preparing the fixed set.
Freeze matches the live read-only GitHub Actions metadata to the selected
repository, run, attempt, jobs, successful acceptance steps, and artifact
names and digests. Missing or unavailable metadata stops the freeze.

Each ZIP supplies its original `acceptance.json` and the exact wheel.
Each receipt identifies its producer platform. Both receipts must identify the same source, projected version,
wheel name and wheel SHA-256, and both wheel members must have identical
bytes. The wheel publisher stamps archive entries with the selected commit
time and uses fixed packaging permissions. Freeze also checks all wheel members, RECORD, public types and
dependencies. The fixed set preserves the selection and both ZIPs as review
evidence and exposes a single wheel as the publishable artifact. Offline
readback replays the byte checks. Owner approval remains a separate step.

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
