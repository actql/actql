# External REST acceptance

Run the Project cases with the CLI and SDK from one ordinary installation.
`ACTQL_CONNECTOR_ADDITION_PUBLIC_CONSUMER` points to its consumer directory.
The Phase 2 Source job supplies this directory after installing the matching
packages.

```sh
node scripts/check-connector-addition.mjs --public-rest
```

[The Project tests](../independent-rest/project-connection.test.mts) build
data-only packages, select the definition in `connectors.json`, and exercise
the public CLI and SDK. The Host owns credential access, requests, page
accounting, validation and the saved results. A transformed page requires
an explicit Local SDK `decodePage` registration. A separate process reads
the saved rows using the original Run without another request or callback.

The installed client resolver checks the package paths and the Node, Host
and SDK identities before importing product code. The independent HTTPS
fixtures own only the test origin, responses and observations. The read
helpers keep the original submission, rows and Run reference. They require
the first public close to settle and inspect the process's open descriptors
while it is still alive. The cancellation helper holds the second response
until the original cancellation attempt returns. Only the Host can confirm a
physical stop.

`installed-modules.mts` verifies the original package cohort used by Record
approval. It checks archive digests, producer identity and the file inventory
before a consumer can use them. The preparation, marker and conformance
tests exercise the fixture checks independently. Running those tests alone
does not establish installed CLI or SDK acceptance.

The timed Values checks compare the first Run's structural explanation and
timestamped rows with a later read of that Run. Timing observations do not
measure the compiler or module initialization count.
