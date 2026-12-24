# Standard Node Client

Install the published standard package with `npm install @actql/node`.
Local execution needs no additional internal package, compiler, Cloud login,
or provider assembly. For fixed release candidates and publication status,
see the [release guide](https://github.com/actql/actql/tree/main/release).

Use Node.js 22.16 or later in the 22.x line, or Node.js 24.0 or later
(`^22.16.0 || >=24.0.0`). The bundled Local Host needs the native
`node:sqlite` connection state, including `DatabaseSync.isOpen` and
[`DatabaseSync.isTransaction`](https://nodejs.org/download/release/v22.16.0/docs/api/sqlite.html#databaseistransaction).
Node.js 23 does not provide the required `isTransaction` API. This Local
requirement does not change the transport-only `@actql/sdk` runtime range.

`@actql/node` exports the same Client, Execution and Result API as the
lightweight `@actql/sdk`. Standard installation includes `@actql/local-node`.
Embedded Local loads that provider only when selected; Remote and connected
Host options remain on the transport Client path.

Use `await client.close()` in `finally`, or asynchronous disposal with
`await using` where supported. It closes this Client's readers and releases its
Local connection lease. Shared Clients stay usable; the final lease waits for
the installed Host's graceful physical shutdown. Reconnect to the same directory
to look up or attach retained Runs. Close never cancels a Run. A failed close
reports `ClientCleanupPending`; retry close on that same Client.

Embedded Local runs checked Values Programs and Programs that read an adopted
DuckDB or File Source. The CLI and SDK share the Local Run and its Named
Results. Connect to the same installation to look up a submitted request,
attach its original Run, or read its retained Results after the input is gone.
See the [Local Host profile](https://github.com/actql/actql/blob/main/packages/local-node/README.md) for installation and HTTP options.

The HTTP Host can use an explicitly configured Sheets profile for finite typed
grid reads and approved dedicated-tab appends.
See the [Sheets guide](https://github.com/actql/actql/blob/main/docs/connectors/sheets.md)
for declarations, credentials, supported Program shapes and unknown outcomes.
Fixture acceptance does not establish real Google service acceptance.
The SDK reads the Account and capacity policy from the adopted Local
installation. Reopen that installation to observe an existing Run under its
current authorization.

Source, Effect and Model installation selections come from the adopted
operator configuration. A Local authorization option may supply an `observe`
callback, a `decide` callback, or both. The adopted Host selects the answering
authorities and includes them in the decision view passed to `decide`.

## Query text and machine input

`aql-text` accepts the implemented query language, including Pipe and admitted
Graph patterns; `sql` selects SQL query heads. The retired
`AQL / PROGRAM / STAGE / STEP / OP` envelope is rejected by the Host before
Run acceptance and provider I/O. JSON/YAML Program remains supported machine
input. Text is never retried as another format, and extensions do not choose
a language. Removal of the old surface does not claim that every adopted
Graph, VecA/TEA or Effect surface is implemented.


## Short Local queries

Adopt the Local installation with the CLI before opening it with the SDK.
Use the installation's state parent as `stateDir`. See the [CLI reference](https://github.com/actql/actql/blob/main/docs/cli.md) for setup.

```js
// This example uses an installation whose state parent is .actql.
import {open} from '@actql/node';
const db = await open({stateDir: '.actql'});
try {
  console.log(await db.sql('SELECT 1 AS id').all());
} finally {
  await db.close();
}
```

Expected output: `[ { id: 1 } ]`. The same code is valid TypeScript; `open`,
`sql`, `all` and awaited `close` are part of the shipped declarations.
`@actql/sdk` is the Remote-only package and needs an existing Host and token.
An `actql://...` connection string also selects a network Host, including when
its hostname is `localhost`; it does not select this embedded Local entry.

`open()` is a thin entry into the existing installed Local Host and its private
connection lease. Its default is CWD/.actql, and `db.info.stateDir` reports the
absolute selected directory. Keep this durable state out of version control.
The existing `connect()` environment/home-directory defaults are unchanged.
For `connect({mode: 'local'})`, use `installation.directory` to select the same
location. Closing or asynchronous disposal uses the same awaited Client cleanup.

Short `sql`/`aql` calls return a native ResultPromise and preserve one request ID
across all awaits. For immediate low-level source admission use `startSource`;
Program `start` is unchanged. These entries preserve the installed language and
connector capabilities. Installing `@actql/node` installs its pinned DuckDB
dependency. `open()` leaves the native DuckDB driver unloaded until an operation
selects it. See the SDK README for Result selection, read limits and recovery.
