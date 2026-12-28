# BigQuery

The installed Source reads declared tables and views through BigQuery SQL.
Features marked ○ are
[planned](../reference/status.md#status-by-environment).

○ BigQuery writes, Google Cloud Storage loads, procedures, and command
Effects for query jobs are planned. It is the warehouse to reach for when product
events, sessions or billing data already live in Google Cloud. The installed
Source selects columns in BigQuery and can push down eligible leading
`WHERE` predicates, including for Sources with a declared read key. The Host
rechecks the original predicate and evaluates remaining filters and
aggregates.

## Sources

Every table and view in the configured dataset is a source:
`bigquery.sessions`, `bigquery.orders`, `bigquery.customers`. Columns and
types come from the dataset's metadata. Nested and repeated fields are read
as objects and arrays. A filter on a partition or clustering column reaches
BigQuery only if it qualifies for [pushdown](#capabilities-and-pushdown).
Filters evaluated only on the Host leave the BigQuery job's bytes scanned
unchanged.

To read another dataset, configure a second connection — `bigquery_raw`, say
— rather than qualifying names inside the Program.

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
a Program, it rejects the Program before a BigQuery query is sent. ActQL
does not use the warehouse primary key automatically for reads.

Ordered pushdown uses `INT64` for sort terms and key tie-breakers.
`BOOL` columns can be projected.

## Types

| BigQuery | ActQL | Notes |
| --- | --- | --- |
| `INT64` | `int64` | |
| `NUMERIC` | `decimal(38, 9)` | Precision and scale are kept; a parameterized `NUMERIC(p, s)` keeps its own. |
| `BIGNUMERIC` | `decimal(76, 38)` | Kept exactly; values beyond ActQL's decimal law fail the read with a named reason rather than rounding. |
| `FLOAT64` | `float64` | Only finite values; `NaN` and infinities fail the read. |
| `BOOL` | `bool` | |
| `STRING` | `string` | |
| `BYTES` | `bytes` | |
| `DATE` | `date` | |
| `TIME` | `time` | Microsecond precision is kept. |
| `DATETIME` | `datetime` | A civil date-time with no zone; never reinterpreted. |
| `TIMESTAMP` | `timestamp` | A UTC instant with microsecond precision. |
| `STRUCT` | `object` | Field names and types are kept. |
| `ARRAY` | `array` | Element type is kept; BigQuery arrays cannot hold `NULL` elements, and neither will ActQL write one. |
| `JSON` | `json` | Typed JSON; SQL `NULL` and JSON `null` stay distinct. |
| `GEOGRAPHY` | `string` (WKT) | Read only. |
| `INTERVAL`, `RANGE` | `string` | Read only. |

Writes convert in the other direction with the same rules; a value that does
not fit the target column fails `check` when it is known statically and the
item otherwise, never silently truncates.

## Effects and operations

A planned keyed write uses the table's declared `PRIMARY KEY` or the key
columns declared for that table in the write connection. The read key is
independent of the Effect's `ID` and write permissions.

Record Effects write by key:

- ○ **insert** — `EFFECT INSERT bigquery.account_scores (col, …)`. The
  Connector chooses streaming inserts for small Effects and a batch load for
  larger ones; which one it chose appears in the Run record.
- ○ **update** — `EFFECT UPDATE bigquery.account_scores ID account_id SET (…)`.
- ○ **upsert** — `EFFECT UPSERT bigquery.account_scores ID account_id SET (…)`,
  applied as `MERGE`.
- ○ **delete** — `EFFECT DELETE bigquery.account_scores ID account_id`.

The key named by `ID` must identify exactly one row. Because BigQuery does not
enforce uniqueness, the Connector verifies it when it builds the Preview, and
a key that matches several rows makes that item `failed` — it is never
applied as a single-row change. An update whose source rows carry two
different values for the same key is refused at `check`. Rows written by a
streaming insert cannot be updated or deleted for a short period (the
streaming buffer); an item that targets one ends `failed` with
`conflict` and can be retried in a later Run.

Tables and content:

- ○ **create table** — `|> CREATE [OR REPLACE] TABLE bigquery.events_30d`
  writes the rows as a whole table in the dataset.
- ○ **store** — `EFFECT STORE bigquery.loads SET (table = 'raw_events', uri = 'gs://acme-landing/events/*.jsonl', source_format = 'JSONL')`
  starts a load job from objects already in Google Cloud Storage into a
  table. Use the [GCS Connector](gcs.md) to put content there first.

Operations:

- ○ **call** — `EFFECT COMMAND bigquery.call ID key INPUT (procedure = 'product.rebuild_scores', args = [...])`
  calls a stored procedure.
- ○ **run_query_job** — `EFFECT COMMAND bigquery.run_query_job ID key INPUT (sql = @statement, destination = 'product.snapshot')`
  runs a query job whose result is written to a destination table. The SQL
  is a parameter the Host checks against the account's permissions; the
  Program cannot assemble it from row values.

Logical items and physical statements are different things. The Connector may
apply a thousand `UPSERT` items as one `MERGE`, but every item keeps its own
identity, Preview entry and outcome.

## Setup

On the adopted BigQuery Site, select the file containing the OAuth bearer
access token.

```json
{
  "version": "actql-installed-bigquery-site/0.1",
  "apiOrigin": "https://bigquery.googleapis.com",
  "credentialSecretPath": "/etc/actql/secrets/bigquery-access-token"
}
```

These fields are part of the Site configuration. Supply the Site's journal and
credential authority settings as well. The Source profile selects the
project, dataset, table and location. Provision the token outside ActQL and
keep it current through the selected credential source.

The Google identity associated with the token needs `bigquery.tables.getData`
and `bigquery.jobs.create` in the project to read, `bigquery.tables.updateData`
to write rows, `bigquery.tables.create` for `CREATE TABLE` and load jobs, and
`bigquery.routines.get` to call procedures. `roles/bigquery.dataViewer` plus
`roles/bigquery.jobUser` cover reads. `roles/bigquery.dataEditor` covers
writes. Read and write connections can use separate identities.

## Capabilities and pushdown

| Operation | Installed Source behavior |
| --- | --- |
| Projection | The query job selects the required declared columns from a single table or view. |
| `WHERE` | The Source can push down a leading filter consisting of comparisons of non-nullable signed 64-bit integer fields to integer literals or equality of non-nullable text fields to printable ASCII literals that need no SQL escaping. Every term of an `AND` must qualify. The Host rechecks the full original predicate on the acquired rows and evaluates the remaining filters. |
| `ORDER BY`, `LIMIT` | Eligible single-Source Sort followed by Take can be delegated to the warehouse. See [Ordered reads](#ordered-reads). |
| Aggregates, windows, joins | Evaluated on the Host. |

### Ordered reads

BigQuery can run the ordered slice for a base table when the checked plan
has one adopted Source, one Sort and one positive Take, with an optional
offset. Selecting columns without renaming or computing values can precede,
follow or sit between the Sort and Take. This applies to structured Programs,
SQL and AQL Pipe. The adopted read key and all sort and projected columns
must be supported by the ordered read. The Host sorts and limits plans with
a filter, renamed columns or computed values when Check establishes a stable
order. The ordinary read also handles views.

The delegated statement verifies the key across the full input before
returning the slice. A duplicate key or a violation of the required input
types or nullability fails the read without rows, even outside the requested
slice.

When a leading `WHERE` is pushed down separately, the Host validates the
declared read key across all pages returned by BigQuery before sorting.
Duplicate keys among those rows fail the read. If the filter stays on the
Host, this validation covers all pages acquired before filtering.

## Preview and reconciliation

○ This section describes the planned write lifecycle.

**Preview.** Updates, upserts and deletes are previewed as `full_diff`: the
Connector reads the target rows by key, records the current values, and the
Preview shows current and new values per row. BigQuery has no row version, so
the Connector records a hash of each target row's current values and
conditions the `MERGE` or `UPDATE` on it; a row changed between Preview and
apply is not updated — the item ends `failed` with `conflict`, and the Run
produces a new Preview if asked to continue. Inserts, table creations and
load jobs are previewed as `targeted`: what would be written and where, and
for `CREATE OR REPLACE` the row count being replaced. A procedure call or
query job previews its name, arguments and destination.

**Reconciliation.** Every write, load and query is a BigQuery job. The
Connector generates the job id itself before sending and records it against
the Effect item, so a lost reply is reconciled by fetching that job: done
with no error means the statement committed, done with an error means
`failed`, still running means the item stays in flight. A job found in the
project's history that does not carry the Effect's job id is not evidence,
and neither is the target row holding the expected value. A streaming insert
has no job and BigQuery offers no lookup by `insertId`, so a lost reply to a
streaming insert leaves the item `unknown`; nothing is resent. A Program that
needs reconcilable inserts uses the batch load path, which is a job.
Operations end `accepted` when the job was created, `applied` when it
reached `DONE` without error, and `unknown` when neither can be established.

## Limits and cost

- Whole-table validation can incur a full scan of the required columns
  even with a small `LIMIT` or an offset past the last row. A smaller
  slice reduces transferred rows. BigQuery bills scanned bytes or
  reservation slot time, so the query can cost as much as a larger read.
  Existing scan and timeout limits still apply. `explain` shows the
  dry-run estimate when available.
- Results are fetched in pages of the API's size; the Connector stops with an
  error, not a partial result, when a limit is reached.
- Streaming inserts are visible immediately but cannot be modified for up to
  90 minutes; batch loads are free but take longer to appear. The Connector
  reports which it used.
- Load jobs and table creation count against the project's daily load and
  DML quotas; a Program that would exceed them fails before sending.

## Example

Daily active users for the last week:

```sql
FROM bigquery.sessions
|> WHERE session_date >= DATE_SUB(CURRENT_DATE(), INTERVAL 7 DAY)
|> AGGREGATE COUNT(DISTINCT user_id) AS dau GROUP BY session_date
|> ORDER BY session_date;
```

Flag accounts in Salesforce whose sessions dropped to zero:

```sql
SELECT a.id AS id, s.last_session
FROM salesforce.accounts AS a
JOIN bigquery.account_activity AS s ON a.id = s.account_id
|> WHERE s.last_session < DATE_SUB(CURRENT_DATE(), INTERVAL 30 DAY)
|> EFFECT UPDATE salesforce.Account
     ID id SET (Activity_Status__c = 'dormant');
```

○ Keep a scores table current:

```sql
SELECT a.id AS account_id, a.description AS notes, s.sessions_30d
FROM salesforce.accounts AS a
JOIN bigquery.account_activity AS s ON a.id = s.account_id
|> INFER `model-task:churn-risk.v1`
     INPUT (notes = notes, active_users = sessions_30d, trend = 'flat') AS risk
|> WHERE risk.outcome = 'ok'
|> SELECT account_id, risk.value.level AS level, risk.value.reason AS reason
|> EFFECT UPSERT bigquery.account_scores ID account_id SET (level = level, reason = reason);
```
