# Snowflake

The installed Source reads declared tables and views through Snowflake SQL.
Features marked ○ are
[planned](../reference/status.md#status-by-environment).

The installed Source can push down eligible leading `WHERE` predicates,
including for Sources with a declared read key. The Host rechecks the
original predicate and evaluates remaining filters and aggregates.
○ Staged file reads, writes, and procedure and task commands are planned.

## Sources

Every table and view in the configured database and schema is a source:
`snowflake.usage_30d`, `snowflake.events`, `snowflake.accounts_dim`. Columns
and types come from Snowflake's information schema.

Files on an internal or external stage are sources too:
○ `LIST_FILES(snowflake, glob => r'@exports/*.csv')` lists them with `resource`,
`version` (the file's MD5) and `path`, and `snowflake.contents` joined on
`resource` and `version` reads a file as a `content_ref`.

To read another schema, configure a second connection — `snowflake_raw`,
say — rather than qualifying names inside the Program.

### Read keys

In the installed Source profile for a table or view, you can declare one
optional `key` as a list of column names. This example declares a
non-nullable `ID` column as the read key.

```json
{"key": ["ID"]}
```

For a composite key, use `["TENANT_ID", "ID"]`. Columns must exist, be
non-nullable and support key comparison. Adoption rejects empty lists,
repeated or unknown columns, and columns that fail these checks.

When Check needs a tie-breaker for a stable order, it appends missing key
columns in the declared sequence. For example, with `["ID"]`, a read ordered
by `SCORE ASC NULLS LAST` with `LIMIT 1` uses ascending `ID` for tied scores.

Ordinary reads can omit `key`. If Check cannot resolve the order required by
a Program, it rejects the Program before a Snowflake query is sent. ActQL
does not use warehouse primary keys or unique constraints automatically
for reads.

Ordered pushdown uses fixed-point `NUMBER(p, s)` columns read as ActQL
`decimal(p, s)` for sort terms and key tie-breakers. `BOOLEAN` columns
can be projected.

## Types

| Snowflake | ActQL | Notes |
| --- | --- | --- |
| `NUMBER(p, s)` | `decimal(p, s)` | Precision and scale are kept. `NUMBER(p, 0)` is read as `decimal(p, 0)` at every supported precision. |
| `FLOAT` | `float64` | Only finite values; `NaN` and infinities fail the read with a named reason. |
| `VARCHAR`, `STRING`, `TEXT` | `string` | |
| `BOOLEAN` | `bool` | |
| `DATE` | `date` | |
| `TIME` | `time` | Nanosecond precision is kept. |
| `TIMESTAMP_NTZ` | `datetime` | No time zone; never reinterpreted through the session zone. |
| `TIMESTAMP_LTZ` | `timestamp` | Stored as UTC; the session time zone affects Snowflake's display, not the value ActQL reads. |
| `TIMESTAMP_TZ` | `timestamp` with offset | The offset is kept; Snowflake does not store the zone name, and neither does ActQL. |
| `VARIANT`, `OBJECT`, `ARRAY` | `json` | Typed JSON; `NULL` and JSON `null` are distinct, as in Snowflake. |
| `BINARY` | `bytes` | |
| `GEOGRAPHY`, `GEOMETRY` | `string` (GeoJSON) | Read only. |

Writes convert in the other direction with the same rules; a value that does
not fit the target column (precision, length, type) fails `check` when it is
known statically and the item otherwise, never silently truncates.

## Effects and operations

Planned writes use the key in the Connector's write Mapping. A declared
`PRIMARY KEY` or `UNIQUE` constraint on a standard table is a claim to verify
in the write Preview. The Source profile's read key is independent of the
Effect's `ID` and write permissions.

Record Effects write by key:

- ○ **insert** — `EFFECT INSERT snowflake.account_scores (col, …)`.
- ○ **update** — `EFFECT UPDATE snowflake.account_scores ID account_id SET (…)`.
- ○ **upsert** — `EFFECT UPSERT snowflake.account_scores ID account_id SET (…)`,
  applied as `MERGE`.
- ○ **delete** — `EFFECT DELETE snowflake.account_scores ID account_id`.

The key named by `ID` must identify exactly one row. The Connector's Mapping
for the table declares which columns form the key; because Snowflake does not
enforce uniqueness, the Connector verifies it when it builds the Preview, and
a key that matches several rows makes that item `failed` — it is never
applied as a single-row change. An update whose source rows carry two
different values for the same key is refused at `check`.

Tables and content:

- ○ **create table** — `|> CREATE [OR REPLACE] TABLE snowflake.active_usage`
  writes the rows as a whole table.
- ○ **store** — `EFFECT STORE snowflake.stages SET (stage = '@exports', path = …, content = content)`
  puts the row's `content` (from `SERIALIZE` or a `contents` source) onto a
  stage.

Operations:

- ○ **call** — `EFFECT COMMAND snowflake.call ID key INPUT (procedure = 'ANALYTICS.REBUILD', args = [...])`
  calls a stored procedure.
- ○ **execute_task** — `EFFECT COMMAND snowflake.execute_task TARGET task_name ID key`
  runs a task once.

Logical items and physical statements are different things. The Connector may
apply a hundred `UPSERT` items as one `MERGE`, but every item keeps its own
identity, Preview entry and outcome.

## Setup

```json
"snowflake": {
  "connector": "snowflake",
  "account": "acme-eu",
  "warehouse": "ANALYTICS",
  "database": "PRODUCT",
  "schema": "USAGE",
  "role": "ACTQL_READER",
  "user": "ACTQL",
  "credentials": {"private_key": {"env": "SNOWFLAKE_PRIVATE_KEY"}}
}
```

Key-pair authentication is the default; a password can be supplied the same
way. The role needs `USAGE` on the warehouse, database and schema and `SELECT`
on the tables a Program reads. For writes, either give the same role `INSERT`,
`UPDATE`, `DELETE`, `CREATE TABLE` and stage privileges, or configure a second
connection with a writing role (`snowflake_write`, role `ACTQL_WRITER`) and
point Effects at it — the policy then distinguishes the two.

On ActQL Cloud the same connection fields apply; the private key is stored in
the Cloud's secret store instead of an environment variable.

## Capabilities and pushdown

| Operation | Installed Source behavior |
| --- | --- |
| Projection | The SQL statement selects the required declared columns from a single table or view. |
| `WHERE` | The Source can push down a leading filter made up of equality comparisons between non-nullable text fields and printable ASCII literals that need no SQL escaping. Every term of an `AND` must qualify. The Host evaluates comparisons on `NUMBER(p, s)` columns, including `NUMBER(p, 0)` compared with an integer literal. For a delegated filter, the Host rechecks the full original predicate on the acquired rows. |
| `ORDER BY`, `LIMIT` | Eligible single-Source Sort followed by Take can be delegated to the warehouse. See [Ordered reads](#ordered-reads). |
| Aggregates, windows, joins | Evaluated on the Host. |

### Ordered reads

Snowflake can run the ordered slice when the checked plan
has one adopted Source, one Sort and one positive Take, with an optional
offset. Selecting columns without renaming or computing values can precede,
follow or sit between the Sort and Take. This applies to structured Programs,
SQL and AQL Pipe. The adopted read key and all sort and projected columns
must be supported by the ordered read. The Host sorts and limits plans with
a filter, renamed columns or computed values when Check establishes a stable
order.

The delegated statement verifies the key across the full input before
returning the slice. A duplicate key or a violation of the required input
types or nullability fails the read without rows, even outside the requested
slice.

When a leading `WHERE` is pushed down separately, the Host validates the
declared read key across all pages returned by Snowflake before sorting.
Duplicate keys among those rows fail the read. If the filter stays on the
Host, this validation covers all pages acquired before filtering.

## Preview and reconciliation

○ This section describes the planned write lifecycle.

**Preview.** Updates, upserts and deletes are previewed as `full_diff`: the
Connector reads the target rows by key, records the current values, and the
Preview shows current and new values per row. Snowflake runs at `READ
COMMITTED`, so reading first is not enough on its own; the Connector also
records each row's `METADATA$ROW_ID` and a hash of its current values, and the
`MERGE` or `UPDATE` it sends is conditioned on them. A row changed between
Preview and apply is not updated: the item ends `failed` with
`conflict`, and the Run produces a new Preview if asked to continue. Inserts
and table creations are previewed as `targeted` (what would be written and
where); `CREATE OR REPLACE` previews the row count being replaced.

**Reconciliation.** Before sending, the Connector binds the Effect item to
the statement it will run: the SQL API `requestId` it generates, and once
known, the `statementHandle` and query id. A lost reply is reconciled by
looking that statement up through the SQL API and `QUERY_HISTORY` **by its
id** — a successful statement in the history that does not carry the
Effect's `requestId` is not evidence. When a batch runs in an explicit
transaction, statement success and commit success are checked separately; a
committed `MERGE` reports which items it affected. An asynchronous statement
is tracked by its handle until it reaches a final state. If none of this
settles the outcome, the item stays `unknown` and nothing is resent.

## Limits and cost

- Whole-input validation can require a full scan of the table or view
  even with a small `LIMIT` or an offset past the last row. A smaller
  slice reduces transferred rows. Scanning and sorting can still consume
  as much warehouse compute as a larger read. Existing return limits and
  statement timeouts still apply. `explain` names the warehouse.
- Results are fetched in chunks of the SQL API's partition size; the Connector
  stops with an error, not a partial result, when a limit is reached.
- `QUERY_HISTORY` in the information schema covers seven days and account
  usage views lag by up to 45 minutes; reconciliation uses the statement
  handle first and falls back to history within those windows.
- Case: Snowflake upper-cases unquoted identifiers. Write resource and column
  names in a Program as they appear in Snowflake; the Connector quotes them
  for you.

## Example

Accounts whose usage fell in the last 30 days, by segment:

```sql
FROM snowflake.usage_30d
|> WHERE trend = 'down'
|> AGGREGATE COUNT(*) AS accounts, AVG(active_users) AS avg_users
     GROUP BY segment
|> ORDER BY accounts DESC;
```

○ Keep a scores table current with a model's judgement:

```sql
SELECT a.id AS account_id, a.description AS notes, u.active_users, u.trend
FROM salesforce.accounts AS a
JOIN snowflake.usage_30d AS u ON a.id = u.account_id
|> INFER `model-task:churn-risk.v1`
     INPUT (notes, active_users, trend) AS risk
|> WHERE risk.outcome = 'ok'
|> SELECT account_id, risk.value.level AS level, risk.value.reason AS reason
|> EFFECT UPSERT snowflake.account_scores ID account_id SET (level = level, reason = reason);
```

Rebuild a reporting table from the warehouse itself:

```sql
FROM snowflake.events
|> WHERE occurred_at >= DATE_SUB(CURRENT_DATE(), INTERVAL 30 DAY)
|> AGGREGATE COUNT(*) AS events GROUP BY account_id
|> CREATE OR REPLACE TABLE snowflake.events_30d;
```
