# Connector authoring in the repository

How a Connector is added to the ActQL repository: where its code lives, what
it declares, what the common Host owns on its behalf, and what its tests
must show. This page is for contributors; during v0.1 the repository takes
Connector changes from the maintainers only (see
[Development](README.md#how-contributions-work-during-v01)). What a Connector is and how one is
designed is in [Building a Connector](../connectors/authoring.md); this page
is the in-repository mechanics.

For a bearer-authenticated HTTPS GET Source, use a `connector.json` definition.
A Project can use the definition directly. Contributors can also package the
definition with the Host and run the shared connector tests.
The common Host does not install packages built by the old
`actql-connector init` and `build` workflow.

## Use a REST definition in a Project

Place the definition inside the Project and set `definition` to its
Project-relative path in `connectors.json`. The definition's `id` must match
the connection's `connector` value.

```json
{
  "version": "actql-connectors/0.1",
  "connections": {
    "dock": {
      "connector": "harbor",
      "definition": "./connectors/harbor/connector.json",
      "credentials": {"token": {"env": "HARBOR_TOKEN"}}
    }
  }
}
```

Run `actql adopt` to use a definition-only connector from both the CLI and
the Local SDK. Adoption retains the original definition. A later process
uses that copy until the next explicit adoption.

From `@actql/local-node`, `publishSource({directory, projectDirectory})`
adopts the Project's definitions in the selected local state directory.

A definition with a `transform` entry needs a Local SDK registration. Set
`installation.restConnectors.projectDirectory` to adopt its Project and
provide `installation.restConnectors.decodePage.dock` for the connection
above. The synchronous function takes a JSON array string containing the
received rows and returns a JSON array string. The Host validates the
returned rows and keeps the provider's continuation. The CLI reports that
the connection requires SDK `decodePage` at adoption. On SDK reconnect,
supply the decoder again to use the connector. Reading an existing Result
uses its saved rows.

## Declarative REST Source route

1. Add `src/connectors/<name>/connector.json`. The generator discovers the
   definition from this path and uses the directory name as the registration.
   The definition's `id` must match it. A definition-only Source needs no
   `connector-bundle.json` or provider factory.
2. Run `npm run build:typescript` followed by
   `node scripts/connector-node-bundles.mjs --write`. Review the generated
   import and registry changes, then run `moon check --target all --deny-warn`.
3. On a clean checkout, run `node scripts/check-connector-addition.mjs
   --rest-only` for the independent generation, type-check and two-page
   read. For public acceptance, use the same script with `--public-rest` and
   point `ACTQL_CONNECTOR_ADDITION_PUBLIC_CONSUMER` at an installed CLI and
   SDK built from the same source. The test adds the definition as Project
   data and exercises project adoption, execution and reading the saved Run
   from a separate process.

The common MoonBit Host owns Site and Catalog creation, authority, request
budgets, response charging, row encoding and result identity. If a provider
response needs extra checks, the Calendar connector shows a factory that
reads the same definition and adds typed page and row checks. Slack shows
how a provider registers several lists and its existing identity and follow-up
operations. [Calendar catalog](../../src/connectors/calendar/catalog/calendar_list.mbt) ·
[Slack provider](../../src/connectors/slack/host/workspace_list.mbt)

### The author input

The independent REST fixture uses this complete definition.
[Fixture definition](../../scripts/fixtures/independent-rest/connector.json)

```json
{
  "version": "actql-rest-connector/0.1",
  "id": "sample_http",
  "origin": "https://source.example",
  "auth": {"kind": "bearer"},
  "connection": {},
  "sources": {
    "entries": {
      "read": {"method": "GET", "path": "/v1/entries", "sizeParameter": "limit"},
      "pagination": {
        "kind": "cursor",
        "items": ["entries"],
        "next": ["cursor"],
        "parameter": "after",
        "pageLimit": 1
      },
      "uniqueKey": "id",
      "fields": [
        {"name": "id", "type": "string", "nullable": false},
        {"name": "label", "type": "string", "nullable": false}
      ]
    }
  }
}
```

`uniqueKey` names a required String column. A field with no `at` uses its
column name as the response field. `sizeParameter` names the provider's
page-size argument, and `pagination.pageLimit` is the provider's per-page
maximum. Use `read.fixed` for ordered fixed query pairs. Their names must
differ from the page-size and cursor arguments. The Host sets the execution,
response and resource budgets.

The project chooses a connection alias in `connectors.json`, refers to the
credential through `credentials.token.env` or `credentials.token.path`, and
adopts the project with the CLI. The connector definition carries no secret
or Account rule. See [Configuration files](../reference/configuration.md)
for the project document and the adoption boundary.

`actql connector build connector.json sample-http` validates the
definition and creates a data-only package in a new directory. The package
keeps the original `connector.json` bytes. Set the Project connection's
`definition` to `./sample-http/connector.json`. For a definition
that declares a transform, supply its `decodePage` when connecting through
the SDK.

### Ordinary conformance and author effort

Start with the independent REST check. It adds a definition, regenerates the
Connector registration, reads two pages, and verifies that the common
sources are unchanged. Run the separate public check with the matching CLI
and SDK consumer to exercise adoption and a saved Run from another process.

For a provider-specific operation, use the Connector's test directory.
Keep a provider response and the expected result independent of the codec
under test. Include an original cursor or target identity and check provider
request counts before and after reopening the Run.

## Layout

A Connector owns its planning, execution, transport glue and foreign
interfaces under its own roots. Common scheduling, assembly and
cross-Connector verification stay outside every Connector tree.

```text
src/connectors/<name>/
  acquisition/        source acquisition
  adapter/            query and physical-value compilation
  compute/            fixed-input compute support (when the system can compute)
  driver/             common Host lifecycle integration
  host/               acquisition Host bridge
  host_native/        native Host bridge
  host_node/          Node Host bridge
  adapters/native/    Connector-specific native FFI (when needed)
  conformance/        test-only real-engine fixtures
  connector-bundle.json  connector declaration and implemented roles

adapters/connectors/<name>/node/
  Node I/O: HTTP, SDK sessions, native integration
```

Three constraints are enforced by repository gates:

1. Common execution packages have no direct or transitive dependency on a
   package under `src/connectors/`.
2. Product packages do not import conformance packages.
3. A Local-only bundle contains no DuckDB package, Node adapter, native FFI
   or linked library marker.

A new Connector extends these Connector-owned roots; it does not add a
product-specific top-level platform package. `src/platform_native/` is
reserved for product-neutral operating-system capabilities such as
filesystems, HTTP and SQLite.

## Declarations

1. Use `connector.json` for a definition-only Source. For provider-specific
   code, register the MoonBit reader in `connector-bundle.json` under
   `acquisition.moonbit` and embed original definitions with `moonbitData`.
   Declare registered writes under `effect.operations` by operation name.
2. Under `installation`, declare a pure codec package as `providerBundle`
   only when one is needed, and owned static files as `assets`. No implicit package resolution,
   external aliases or undeclared filesystem dependencies.
3. If the system can compute (filter, aggregate, …), declare the typed
   contribution under `compute.moonbit`, including its configuration type, pure
   construction function, registration accessor, contribution factory and
   diagnostic error types. Use `compute.node` for its Node execution contribution.
4. Regenerate the assemblies and check them:

   ```sh
   node scripts/connector-node-bundles.mjs --write
   node scripts/connector-compute-bundles.mjs --write
   moon check --target all --deny-warn
   ```

   The shared registrations and the physical-engine inventory come from the
   manifests. Regenerate their outputs from the declarations.

5. Restore the typed Catalog and SourceViews through the common row-source
   Host (`client_row_source_host`), using its Mapping factory and
   check-environment permission checks. The driver never constructs evidence
   or accepts operations the Connector did not declare.

A row-addressable Mapping keeps a required non-nullable scalar identity. A
collection-only Mapping has no primary identity and a typed collection
identity, and permits create only. Unsupported operations are refused at
registration and check, never carried into a physical send.

## What the common owner does, and what the driver supplies

A common MoonBit reader supplies the request shape and the meaning of the
provider response. A registered write supplies the target, request,
response classification and any confirmation read. The Host owns
Account and credential checks, consent, limits, physical send, durable
claims and receipts, cancellation, and cold recovery.

Read codecs declare the finite request and decode the charged response. The
Host owns page advancement, current authority, retry, capture, input binding,
and Source evidence. Keep provider errors and empty pages distinct.

Write codecs declare the original target, the request based on mapped values,
the response outcome, and any provider confirmation read. The Host checks
the operation against the Mapping, applies the Account and approval policy,
and persists the request and receipt before continuing. A recovery attempt
uses its original target, requested values, and durable claim.

Classify a refusal only from semantic facts observed before the send; a
refusal marker is not a catch-all for exceptions, rate limits, missing
responses or physical stops. A system with no authoritative lookup or
idempotency must leave a possibly-sent write `unknown`. Never synthesize
success from reading back an equal value.

Close and cleanup failures stay on the same retry handle; completion is
marked only after close succeeds. A retry releases resources — it never
repeats a read, a computation, a Preview, an approval or a send.

### Opaque values and generated bindings

`ConnectorRuntimeHandle` and `ConnectorRuntimeOwner` expose no MoonBit object
layout. Keep each original handle with its issuing runtime namespace; do not
spread it, serialize it, cast it to a record or inspect numeric fields. A
matching JavaScript shape is neither the original value nor permission to use
it. Ordinary Connector authors forward these handles through the supported
installation API without decoding them.

When maintaining a Host binding or a boundary test, use the public accessor
for the actual returned type in that same namespace, then decode only its
declared result with the generated compiler binding. For example, an opaque
`ExecutionCapacity` must pass through `clientProgramSerializationCapacityBytes`
before the returned `(Int64, Int64)` tuple is inspected. Applying a tuple field
accessor directly to the capacity is invalid. Fixed arrays, tuples, records and
Options do not share a layout merely because they contain similar values;
qualify the actual compiled export rather than guessing a representation from
its JavaScript appearance. Do not construct an Option, tuple or record as a
substitute for an opaque original.

### Original SQL Job Source installation

BigQuery's `connector-bundle.json` registers the adopted MoonBit Source.
The registration checks the selected Get Table bytes against the adopted
target and prepares the provider request and typed reply against the original
selected columns. The adopted HTTP reader owns the current Account, credential,
RowRun and response budget.

The shared reader commits the original POST before sending it. The provider
Job name derives from the same Source occurrence. Each later GET uses the
original accepted handle. A cold replay observes the saved refusal or unresolved
attempt on the same Run. Only the original dispatch can send the POST.
See [BigQuery installed Source boundaries](../../adapters/connectors/bigquery/site/README.md#adopted-bigquery-table-source).

## Tests a Connector must pass

Reuse the common MoonBit registration, value comparison, prepare-refusal,
response recovery, and cleanup checks. Add independent provider data for the
system-specific cases:

- supported registration and preparation; refusal of undeclared operations
  and incomplete hook sets;
- exact typed values, selectors, targets and request identity, including
  Unicode;
- zero sends before approval, one send per granted claim;
- saved-success and unknown reconstruction without a resend;
- refusal on current authority or target changes before the send;
- a failed cleanup keeps the record of the attempt, and a retry does not recompute;
- finite codec and transport limits, with exact and one-short cases;
- adoption and a retained Run read using the public CLI and SDK.

A local responder stands in for the real service in tests; tests against the
real service are separate, and fixture results do not stand in for them.
Declare the query and write profile the Connector actually supports rather
than every language shape.

## Standard CREATE writes

Declare a CREATE operation by name under `effect.operations` and select the
common Create registration. The Connector supplies the original target,
the Create request from the mapped values, and the provider's response
classification. The common Host selects the operation from the admitted
Mapping and controls approval, eligibility, physical send, and confirmation.
Use the GitHub comment registration as the working example.
[GitHub write implementation](../../src/connectors/github/host/)

## Authoring completion criteria

Completing the resource-management refactoring also requires a small external
Connector to be practical to author. A common API alone does not establish
completion. Standard REST reads must work from one author-owned definition and,
where needed, a small JavaScript transformation. They must not require a new
MoonBit module, an internal bridge, manual capacity arithmetic, or changes to
the Core or Host for each new Connector.

### Responsibility boundary

| Owner | Responsibility |
| --- | --- |
| Core | Language meaning, types, checked declarations and Plan; original Program, Parameters and checked results used by execution and publication |
| Host | Connection and Credential scope, Run and Ledger ownership, reservation, current checks, attempts and transfer, reader lifecycle, cancellation, physical release and cleanup retry, Preview, Approval, durable claim, Receipt and reconciliation |
| Connector | SourceView, Mapping, Command and Capability declarations; provider-specific requests, paging facts, transformations, version guarantees, conditional writes and response evidence |

Ordinary Connector implementations must not create Runs or Ledgers, manipulate
`CapacityPlan` or `PreparationCapacity`, call internal Core Run checks, or own
a second approval, retry or cleanup state machine. A specialized SQL, file or
Native driver may supply the necessary physical operations and close evidence;
the same Host still owns their lifetime, accounting and authority.

The standard authoring surface is a thin build-time projection into the existing
manifest, SourceViews, Mapping, Command and Host installation contracts. It must
generate repeated registration, export and verification metadata from the same
author definition while retaining closed shapes, types, identities and ownership
checks. It must not introduce another runtime language, checker, policy engine
or resource owner. Proposed names such as `defineConnector` do not establish an
implemented API.

### Complete one ordinary path at a time

Start with one external REST Read Connector through the normal installation,
SDK and Host. A common ManagedReader must own original-reader acquisition,
Account and Credential binding, current and cancellation checks, attempt and
byte charging, response custody, physical stop and cleanup retry. Charge bytes
before decoding. Providers retain their actual request, cursor and response
semantics. Moving back to an unaccounted `readPages` path is not a migration.

Use that working path to replace duplicated Notion and Calendar reader
lifecycle code. Derive standard Effect request facts, write operations,
footprints, HTTP dispatch and request CIDs where the declaration determines
them uniquely. Providers retain request transformation, response classification,
target/version observation, conditional writes and authoritative reconciliation.
GitHub CREATE and Sheets append are representative Effect consumers; provider
confirmation rules remain mandatory. A lost reply stays Unknown without
authoritative evidence, with no hidden resend or inferred success.

Move Local Files Run creation, live-run retention, duplicate checks and
retirement to the common Host. Keep safe Root/FD operations, file content and
version comparison in the physical driver. Retired Runs must release their
references rather than accumulate toward a connection-wide limit.

For each completed path, remove its replaced lifecycle implementation,
compatibility aliases, dummy readers and old internal API dependencies in the
same coherent change. Existing supported behavior must work through the new
path; changing it to Unsupported does not satisfy removal. A simultaneous
rewrite of every Connector is not required.

### Acceptance evidence

Provide a scaffold and shared conformance harness, then use them as an external
author to add a new standard REST Read Connector. Verify the following:

- One definition and optional small glue code suffice. No custom MoonBit or
  per-Connector Core/Host change is required; an advanced driver remains
  available for genuinely specialized operations.
- Multiple connections remain independent. Program input cannot replace the
  installed origin, method, Credential, scope or provider identity.
- Zero, one and multiple pages, bounds, provider refusal, current loss,
  cancellation and cleanup failure use the common Host lifecycle. Physical
  close acknowledgement and retry retain the same original resources.
- Standard CREATE does not require authors to implement six internal hooks.
  There are zero sends before Approval and at most one per approved claim;
  lost replies remain Unknown, and restart retains the same request binding.
- Ordinary Connector code has no Run, Ledger or capacity-management machinery.
  Deleting the replaced interfaces still leaves supported normal paths working.
- Record handwritten files and lines, required commands, setup time, additional
  callbacks and Core changes. These are measured authoring costs, not arbitrary
  line-count limits. Separate provider-specific code from Host plumbing.
- At the same integrated SHA, the normal package, public SDK and actual Host
  execute, publish and release representative reads and Effects. Source checks,
  mocked ports and separate branch successes do not substitute for that result.

Keep the original Program, CheckedProgram, Plan, Ledger and authority through
these paths. Apply the [capacity policy](../design/capacity-policy.md) to real
resources and input-proportional simultaneous storage; do not make fixed
wrapper inventories another authoring or completion requirement. Compare
parse, check, compile, quote and external-current counts and representative
runtime cost so the facade adds no duplicate preparation or I/O.
