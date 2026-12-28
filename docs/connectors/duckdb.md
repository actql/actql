# DuckDB

An administrator-provisioned Local Source can read declared DuckDB tables and
views from both the CLI and the Local SDK. Features
marked ○ are
[planned](../reference/status.md#status-by-environment).

○ DuckDB table writes and copying content to files are planned. DuckDB can
also serve as the Host's Compute engine for operations such as joins across
Sources. `explain` lists that Compute selection in the Engine column,
separately from the Site.

## Sources

The installation selects the database file, schema, table or view, and query
alias. Programs can read the declared relations through their adopted aliases.
Columns and types come from the file's catalog. A declared `PRIMARY KEY` or
`UNIQUE` constraint provides key evidence for read planning.

Parquet and CSV files that DuckDB can read are exposed through the
[Local files](local-files.md) Connector instead; this Connector is for the
tables inside the database file.

## Types

| DuckDB | ActQL | Notes |
| --- | --- | --- |
| `TINYINT`, `SMALLINT`, `INTEGER`, `BIGINT` | `int64` | |
| `HUGEINT`, `UHUGEINT`, `UBIGINT` | `decimal(39, 0)` | Values outside `int64` are kept as decimals. |
| `DECIMAL(p, s)` | `decimal(p, s)` | Precision and scale are kept. |
| `FLOAT`, `DOUBLE` | `float64` | Only finite values; `NaN` and infinities fail the read. |
| `BOOLEAN` | `bool` | |
| `VARCHAR` | `string` | |
| `BLOB` | `bytes` | |
| `DATE` | `date` | |
| `TIME` | `time` | Microsecond precision is kept. |
| `TIMESTAMP` | `datetime` | No zone; never reinterpreted. |
| `TIMESTAMP WITH TIME ZONE` | `timestamp` | A UTC instant. |
| `INTERVAL` | `string` | Read only. |
| `STRUCT` | `object` | |
| `LIST`, `ARRAY` | `array` | |
| `MAP` | `json` | |
| `JSON` | `json` | |
| `UUID` | `string` | |
| `ENUM` | `string` | |

For planned writes, those conversions apply in the other direction. An
out-of-range value or an unknown enum label would fail at `check` if known
statically, or fail the Effect item otherwise.

## Effects and operations

○ The planned record Effects write by key.

- ○ **insert** — `EFFECT INSERT duckdb.customer_sentiment (col, …)`.
- ○ **update** — `EFFECT UPDATE duckdb.customer_sentiment ID customer_id SET (…)`.
- ○ **upsert** — `EFFECT UPSERT duckdb.customer_sentiment ID customer_id SET (…)`,
  applied as `INSERT … ON CONFLICT DO UPDATE`.
- ○ **delete** — `EFFECT DELETE duckdb.customer_sentiment ID customer_id`.

The planned `ID` selection requires exactly one matching row. A declared
`PRIMARY KEY` or `UNIQUE` constraint supplies that evidence. When the connection
selects key columns without a constraint, the planned Preview would verify
their uniqueness and fail an item if the key matches several rows. Conflicting
updates for the same key would fail at `check`.

○ Table creation and file copies are also planned.

- ○ **create table** — `|> CREATE [OR REPLACE] TABLE duckdb.active_usage`
  writes the rows as a whole table in the database file.
- ○ **store** — `EFFECT STORE duckdb.files SET (path = 'exports/' || name, content = content)`
  copies the row's `content` (from `SERIALIZE` or a `contents` source) to a
  file under the connection's `root`, through DuckDB's `COPY`. The path is
  resolved under `root`; a Program cannot name a path outside it.

## Use a provisioned Local Source

DuckDB Sources require a provisioned installation. For CSV exports, use the
[Local files](local-files.md) connection in `connectors.json` and adopt it
with `actql adopt`.

For a DuckDB database, use the Local installation and read-only Source
configuration supplied by your administrator. The CLI needs the runtime
paired with that installation. With the alias `records` already declared,
adopt the configuration and query it as follows.

```sh
actql --mode local --config-root /path/to/config --config-file config.json adopt
actql --mode local --config-root /path/to/config --config-file config.json \
  sql 'SELECT id, amount FROM records ORDER BY id' --format jsonl
```

The Local SDK opens the adopted state directory from that same installation.

```js
import {connect} from '@actql/node';

const client = await connect({
  mode: 'local',
  installation: {directory: '/path/to/install'},
});
try {
  const rows = await client.sql('SELECT id, amount FROM records ORDER BY id').all();
  console.log(rows);
} finally {
  await client.close();
}
```

The Host opens the database file with its pinned DuckDB version. It refuses
incompatible files without converting them.

## Capabilities and pushdown

| Operation | Installed Source behavior |
| --- | --- |
| Projection | For a supported filter followed by a selection of unqualified columns, the native query selects those columns. Other reads can scan the whole declared input. |
| `WHERE` | A leading comparison can use an unqualified `number` column on the left and a literal on the right with `=`, `<>`, `<`, `<=`, `>` or `>=`. A `boolean` column supports equality. |
| `ORDER BY`, `LIMIT` | For one adopted input, a numeric Sort followed by a positive Take can use a second query, optionally with `OFFSET`. The plan may select columns without renaming or computing values, including in SQL and AQL Pipe. The sort needs a single non-null `number` column as a candidate key to break ties. DuckDB validates the original input and transfers the slice in the same transaction. |
| ○ Other predicates and sorts | `IN`, `LIKE`, date expressions and text sorting fall outside those native Source queries. |
| Aggregates, windows, joins | The Host plans these operations separately. DuckDB can run a join as a compute engine even when neither input comes from a DuckDB table. |

## Preview and reconciliation

○ This section describes the planned write lifecycle.

**Preview.** Updates, upserts and deletes are previewed as `full_diff`: the
Connector reads the target rows by key inside a transaction, records the
current values, and the Preview shows current and new values per row. At
apply time the write runs in a transaction that re-reads the rows and compares
them with the previewed values; a row changed in between is not updated — the
item ends `failed` with `conflict`, and the Run produces a new Preview if
asked to continue. Inserts, table creations and file copies are previewed as
`targeted`: what would be written and where, with the row count or the
content identity and byte size, and for `CREATE OR REPLACE` the row count
being replaced.

**Reconciliation.** Writes run in one transaction per Effect batch, and the
Connector records the Effect item ids in a ledger table inside the same
database file (`actql_effects`) within that transaction, so the write and
its record commit together or not at all. A crash before commit leaves
nothing applied and nothing recorded; a crash after commit but before the Host
heard the reply is reconciled by reading the ledger table for the item ids —
the target table holding the expected values is not what settles it. A file
copy is recorded in the same `actql_effects` ledger before the `COPY` and
reconciled from it; the file's checksum alone is not evidence. There is no network reply to lose, so outcomes are `applied` or
`failed`; `unknown` arises only from a crash and is settled from the ledger.

## Limits and cost

- The installed Source opens the selected database file read-only in the Host
  process.
- Large results stay inside DuckDB until the Program needs them in the
  engine; the Program's row and byte limits apply to what crosses that
  boundary.
- Reads use local CPU, memory and disk. The Host's memory ceiling bounds
  how much DuckDB may hold.

## Example

Top customers by open order value:

```sql
FROM duckdb.orders
|> WHERE status = 'open'
|> AGGREGATE COUNT(*) AS order_count, SUM(amount) AS total
     GROUP BY customer_id
|> ORDER BY total DESC
|> LIMIT 20;
```

○ Keep a local table of model judgements current:

```sql
SELECT c.id AS customer_id, c.notes
FROM duckdb.customers AS c
|> INFER `model-task:sentiment.v1` INPUT (notes) AS s
|> WHERE s.outcome = 'ok'
|> SELECT customer_id, s.value.label AS sentiment
|> EFFECT UPSERT duckdb.customer_sentiment ID customer_id SET (sentiment = sentiment);
```

○ Export the result as a CSV file next to the database:

```sql
FROM duckdb.customer_sentiment
|> SERIALIZE FORMAT CSV ORDER BY customer_id
     OPTIONS (name = 'sentiment.csv', header = TRUE, null_marker = '')
|> EFFECT STORE duckdb.files SET (path = 'exports/' || name, content = content);
```
