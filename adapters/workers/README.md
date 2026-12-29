# Workers boundary verification

The installed Workerd Host uses the same MoonBit Host and SDK operations as
Local. The Node-side Miniflare harness exercises that connection in a local
Worker. A successful startup alone establishes neither execution nor recovery.

## Run the checks

From the repository root, use the pinned Node and MoonBit versions. Set
`MOON_HOME` and put its `bin` directory on `PATH`. The root install prepares
the JavaScript tools from their TypeScript sources.

```sh
npm ci
npm ci --prefix adapters/workers --ignore-scripts
npm test --prefix adapters/workers
```

[verify.mts](verify.mts) checks the generated composition, fixtures and portable
standard-library inventory. It builds the MoonBit links, prepares the SDK,
checks the conformance bundle and runs the Node and Workerd suites. Missing
tools or failed runtime startup fail verification. The Linux `workers` job
also runs the fixture metadata and isolated Core checks before this command.
See the [CI workflow](../../.github/workflows/ci.yml) for the exact setup.

## Install and reopen a Host

[installWorkersHost](installed-host.mts) takes a trusted
`WorkerdHostInstallation`. The installer supplies the runtime originals, storage
and Account access, clock, physical hash seed and physical ports. SDK connection
options cannot replace the runtime or Journal. Install once and keep the
returned opener for the lifetime of the registration.

```ts
const open = installWorkersHost(installation);
const host = await open({mode: 'local', owner: 'local', durability: 'volatile'});
try {
  const client = await host.connect();
  try {
    await useClient(client);
  } finally {
    await client.close();
  }
} finally {
  await host.close();
}
```

The opener owns an in-memory filesystem and Journal. A new connection from
the same opener can read an authorized saved Run and its named Results
without starting the Run again. Calling `installWorkersHost` again creates
an independent registration, even with identical installation inputs.
The [runtime tests](runtime.test.mts) cover both cases. They also check that
an independently produced Run is refused before admission or physical start.

A connection holds one lease. Release the client before closing its Host.
If Journal cleanup returns `ClientCleanupPending`, keep the original owner
for recovery. The [recovery fixture](installed-result-parity.fixture.mts)
checks that concurrent retries return the original Journal once while a
separate registration can finish independently.

The installed Host supports adopted HTTP Models with
`"tls_authority": "system_ca"` and `operation_timeout_ms` in the Model HTTP
policy. A policy specifying `ca_path` or `connect_timeout_ms` is refused
before any request. The [Model transport tests](model-http-transport.test.mts)
cover signed approval, cancellation, settlement and Result reread.

## Runtime and conformance boundaries

- [Workers composition](../../scripts/workers-composition.mts) selects Local
  Compute for the shared Host and a separate reference Compute profile for
  tests. The manifest subset excludes unselected connectors before resolving
  their dependencies. Changing the generated composition requires review of
  the selected declarations and the resulting dependency graph.
- [The loader](moon-runtime.mts) stages `bridge.mjs` from
  `client_values_host_abi` for the installed Host. Verification also stages
  `fixture.mjs` from `workers_conformance`. The [loader tests](moon-runtime.test.mts)
  inspect the original linked JavaScript, including the asynchronous reference
  bridge. Keep handles and exception tags inside their originating runtime.
- [The conformance build](build.mts) checks resolved inputs and reports raw
  and gzip sizes for the test bundle. The [Core probes](core-conformance.test.mts)
  exercise control history, a lost Journal COMMIT reply, acknowledged Result
  bytes and authorized Catalog aliases. The [Workerd tests](runtime.test.mts)
  check that planning starts no work or outbound requests.

The loader verifies the pinned MoonBit entropy declaration before replacing
it with the Host's signed 32-bit seed. That seed controls physical hash layout.
Canonical identities and authorization are independent of the seed. The loader
also verifies the scheduler declaration and call before adapting the test
scheduler. Unexpected generated imports and ambient I/O fail inspection.

## Local harness

[The harness](runtime.mts) uses the versions pinned in
[package-lock.json](package-lock.json). Compatibility date `2026-09-11`
enables `nodejs_compat` for synchronous Ed25519 operations. The installed
bundle check allows only `node:crypto` among Node builtins.
`disable_nodejs_fs_module` keeps `node:fs` unavailable.

Miniflare runs with `cf: false` to disable its optional external metadata
fetch. The outbound service counts requests and denies network access.
The shared `dispose()` checks for zero attempts by default, even when the
Worker catches an error. Intentional probes declare an exact
`expectedOutbound` count.

These tests cover the local configurations under test. Deployment limits,
durability across Worker restarts and Workers Wasm require separate evidence.
