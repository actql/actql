# Local files

The installed Project connection reads declared CSV tables and File listing
and content. It also supports a scoped, long-form file STORE Effect. Features
marked ○ are
[planned](../reference/status.md#status-by-environment).

Use the Local files Connector for exports, fixtures, and output from tools
on the same machine. Its Site is `host:local`. ○ Parquet and JSON-lines
table reads, table writes, general file STORE, deletions, and moves are
planned.

## Node Local availability

In `@actql/node` Local mode, the Project connection exposes File listing
and content sources. These reads require an admitted Local Account for the
selected operation as well as filesystem access under `root`.

The installed Project connection also supports read-only CSV tables declared
in `connectors.json`. A table such as `local.small` can use `"path": "small.csv"`,
`"key": ["id"]` and `"columns": {"id": "int64", "name": "string"}`. Read it
with `SELECT id, name FROM local.small ORDER BY id`. This profile reads one
UTF-8 file under `root` with a header and explicit `int64` and `string` columns.
The reader accounts for the file against the transfer budget and emits one
Source page at a time, up to 1 MiB per page. The admitted row bound depends
on the file size, column count and available memory. Invalid cells, duplicate
declared keys and exhausted budgets cause the whole read to fail. The broader
formats, inferred types and table Effects below describe the Connector design.

## Sources

Each table you declare in the connection is a source: `local.orders`,
`local.customers`. A table has a file and a format. ○ A directory of files with the
same schema is planned.

- **CSV** — the header row gives column names; types are declared in the
  connection. ○ Inferring the types from a sample is planned.
- ○ **Parquet** — columns and types come from the file.
- ○ **JSON lines** — one object per line; columns and types are declared.

A table's key is the one declared in the connection (`"key": ["id"]`); a
table without a declared key has none, and Effects that need one are refused
at `check`.

Files are sources too, independent of any table declaration:

- `local.files` — files under the root: `resource`, `version` (a hash of
  size and modification time, or the file's content hash when the connection
  sets `"version": "content"`), `path`, `size` and `modified_time`.
  `LIST_FILES(local, glob => r'inbound/*.pdf')` is the same listing by path;
  the bare connection is valid because it is the connection's only listing
  source.
- `local.contents` — the content of files: `resource`, `version`, `path`,
  `media_type` (from the extension, overridable in the connection) and
  `content`, a `content_ref`. Join it on `resource` and `version` from
  `LIST_FILES`.

Extension-derived defaults use the shared [file media type profile](../reference/types-and-functions.md#default-file-media-types).
In particular, Markdown defaults to `text/markdown`; a configured media type
remains a separate original choice.

A path can also point into a bucket (`gs://…`, `s3://…`) when the
corresponding storage Connector is configured; the file is read through it.

## Types

| Format | ActQL | Notes |
| --- | --- | --- |
| CSV | declared types, or inferred from a sample and then fixed | `string`, `int64`, `float64`, `decimal(p, s)`, `bool`, `date`, `timestamp`; an unparseable cell fails the read, never becomes `NULL`. |
| Parquet logical types | `int32`/`int64` → `int64`; `float`/`double` → `float64`; `decimal` → `decimal(p, s)`; `string`/`enum` → `string`; `date` → `date`; `timestamp` with zone → `timestamp`, without zone → `datetime`; `list` → `array<…>`; `struct`/`map` → `json` | Nanosecond timestamps keep their precision. |
| JSON lines | declared types | A declared `json` column keeps nested values as typed JSON. |
| File metadata | `path` → `string`, `size` → `int64`, `modified_time` → `timestamp`, `content` → `content_ref` | |

## Effects and operations

Tables:

- ○ **store rows** — `EFFECT STORE local.<table>` writes the Program's rows to
  a declared CSV, Parquet or JSON-lines table. The rows replace the table's
  contents. The connection supplies the path and format.
- ○ **create table** — `|> CREATE [OR REPLACE] TABLE local.<name>` writes the
  rows as a new table under the root, in the connection's default format
  (`"default_format": "parquet"`), and declares it so later Programs can read
  it. `CREATE` fails if the table exists; `CREATE OR REPLACE` replaces it.
- ○ **delete rows** — `EFFECT DELETE local.<table> ID key` removes rows by the
  table's declared key by rewriting the table with the remaining rows.

Files:

- ○ **write file (short form)** — `EFFECT STORE local.files SET (path = …, content = content [, overwrite = TRUE])`
  writes the row's `content` (from `SERIALIZE` or a `contents` source) to a
  path under the root.
- ○ **delete file** — `EFFECT DELETE local.files ID path` removes a file.

Operations:

- ○ **move** — `EFFECT COMMAND local.move TARGET path ID key INPUT (destination = …)`
  renames or moves a file under the root; the destination must not exist
  unless `overwrite = TRUE` is also given.

Paths are resolved under `root`; a Program cannot name a path outside it, and
neither can an Effect.

## Setup

```json
"local": {
  "connector": "local",
  "root": "./data",
  "default_format": "parquet",
  "tables": {
    "orders": {"path": "orders.parquet", "key": ["id"]},
    "customers": {"path": "customers.csv", "key": ["id"], "columns": {
      "id": "string", "name": "string", "segment": "string", "signed_up": "date"
    }},
    "customer_segments": {"path": "out/customer_segments.parquet", "key": ["id"]}
  }
}
```

`root` is relative to the configuration file. The Host process needs read
access under the root for sources and write access for Effects. The Local
Account controls ActQL operations on the selected resources. On ActQL Cloud
a `local` connection refers to the Cloud worker's own storage.

## Capabilities and pushdown

| Operation | Installed Source behavior |
| --- | --- |
| CSV reads | The reader validates the entire bounded file, including cells outside the output columns. The Host applies projection, filtering, ordering and limits. |
| ○ Parquet projection and filtering | Planned reads can select columns and skip row groups whose statistics exclude a match. The Host still checks the predicate on candidate rows. |
| ○ JSON Lines reads | The planned reader parses whole records before the Host selects columns. |
| Aggregates, joins | The Host chooses a compute engine for these operations. |

## Preview and reconciliation

**Preview.** Table stores and file writes are `targeted`: the Preview shows
the table (or path), its format, the row count or the content identity and
byte count, and whether an existing file would be replaced. Deletes and moves
are `full_diff`: the current file's size, modification time and checksum are
read and shown, and the operation is conditioned on them, so a file changed
in between makes the item `failed` with `conflict`.

**Reconciliation.** Writes go to a temporary file and are renamed into place,
so a crash never leaves a half-written file. A crash between the
rename and its record is possible. Before the rename the Connector journals the
item (id, destination, content identity) under the root; reconciliation
reads that journal. A file whose checksum happens to match, or the absence of a
file, is not evidence on its own. A file at the destination with another checksum is not evidence;
the item stays `unknown` and nothing is rewritten.

## Limits and cost

- Files are read at the start of a Run and pinned: a file changed during the
  Run is not re-read.
- Reads are bounded by the Program's row and byte limits; a file larger than
  the byte limit is refused rather than truncated.
- Two Hosts must not write under the same root at the same time; the
  Connector takes an advisory lock per table while it writes.
- There is no external charge; the limits are the machine's disk and memory,
  and the Host's capacity policy.

## Example

Order totals per customer segment:

```sql
FROM local.orders AS o
JOIN local.customers AS c ON o.customer_id = c.id
|> WHERE o.status = 'open'
|> AGGREGATE COUNT(*) AS orders, SUM(o.amount) AS total GROUP BY c.segment
|> ORDER BY total DESC;
```

○ Classify customers from their notes and write the result as a Parquet table:

```sql
FROM local.customers
|> INFER `model-task:segment.v1` INPUT (name, notes) AS seg
|> WHERE seg.outcome = 'ok'
|> SELECT id, seg.value.segment AS segment
|> EFFECT STORE local.customer_segments;
```

○ Archive the inbound files that a Run has processed:

```sql
FROM LIST_FILES(local, glob => r'inbound/*.csv') AS f
|> WHERE f.modified_time < TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 1 DAY)
|> EFFECT COMMAND local.move TARGET path ID path INPUT (destination = 'archive/' || path);
```
