# Google Cloud Storage

The installed Source provides object listings and versioned content reads.
Features marked ○ are
[planned](../reference/status.md#status-by-environment).

A Program can pick up files other systems drop in a bucket. ○ Upload,
replacement, metadata changes, deletion, copy, and composition are planned.

## Sources

- `gcs.objects` — objects in the bucket: `resource`, `version` (the
  generation), `name`, `size`, `content_type`, `generation`,
  `metageneration`, `storage_class`, `updated`, `md5`, `crc32c`, `metadata`
  (custom metadata as a JSON object). The key is `name`. Supply a listing
  prefix to narrow the request. `LIST_FILES(gcs, glob => r'inbound/*.csv')`
  selects paths from the listing and returns `resource`, `version` and `path`.
- `gcs.contents` — the content of objects: `resource`, `version`, `name`,
  `media_type` and `content`, a `content_ref`. Join it on `resource` and
  `version` from the listing; the Connector reads only the generations the
  join names. The rows of a CSV, Parquet or JSON-lines object are available
  as a typed table through the [Local files](local-files.md) Connector's
  table sources when you point one at a `gs://` path.

`version` is the object's generation, so a Program reads exactly the bytes it
listed even if the object was overwritten in between.

## Types

| GCS field | ActQL | Notes |
| --- | --- | --- |
| `name`, `content_type`, `storage_class`, `md5`, `crc32c` | `string` | Checksums are base64 as GCS returns them. |
| `size` | `int64` | Bytes. |
| `generation`, `metageneration` | `int64` | `version` is the generation as a string. |
| `updated` | `timestamp` | UTC. |
| `metadata` | `json` | Custom `x-goog-meta-*` entries as an object of strings. |
| `content` | `content_ref` | With `media_type` from `content_type`. |

## Effects and operations

Record Effects write by `name`:

- ○ **update** — `EFFECT UPDATE gcs.objects ID name SET (content_type = …, storage_class = …, metadata = …)`
  rewrites the object's metadata or storage class without changing its
  content. A storage class change is a rewrite in place that produces a new
  generation.
- ○ **delete** — `EFFECT DELETE gcs.objects ID name` deletes the object
  (the generation it was previewed at).

Content:

- ○ **upload** — `EFFECT STORE gcs.objects SET (name = …, content = content [, content_type = …, overwrite = TRUE])`
  creates an object from the row's `content` (a `content_ref` from
  `SERIALIZE` or from a `contents` source). Without `overwrite` the write
  requires that no object of that name exists; with it, the write replaces
  the generation seen in the Preview.

Operations:

- ○ **copy** — `EFFECT COMMAND gcs.copy TARGET name ID key INPUT (destination = 'other-bucket/path/file.csv')`
  copies an object, within the bucket or to another bucket the account can
  write.
- ○ **compose** — `EFFECT COMMAND gcs.compose TARGET destination ID key INPUT (sources = ['part-1.csv', 'part-2.csv'])`
  concatenates up to 32 objects into one.

## Setup

On the adopted GCS Site, select the environment variable containing the
OAuth bearer access token.

```json
{
  "version": "actql-installed-gcs-site/0.1",
  "apiOrigin": "https://storage.googleapis.com",
  "tokenEnvironment": "ACTQL_GCS_ACCESS_TOKEN"
}
```

These fields are part of the Site configuration. Supply the Site's journal and
credential authority settings as well. Provision the token outside ActQL and
make it available to the Host process.

The Google identity associated with the token needs `storage.objects.list`
and `storage.objects.get`
to read, `storage.objects.create` to upload, `storage.objects.update` to
change metadata, and `storage.objects.delete` to delete or replace;
`roles/storage.objectViewer` and `roles/storage.objectAdmin` cover these.
An in-place storage-class rewrite needs `storage.objects.get`,
`storage.objects.create` and `storage.objects.delete` for the original object.
A copy needs source get and destination create, plus destination delete when
replacing an object. The selected operation must also have any permissions
needed to observe and preserve its applicable access controls, retention and
other unchanged metadata. These technical requirements do not replace Account
authorization or approval. See Google's [method permissions](https://docs.cloud.google.com/storage/docs/access-control/iam-json).
The adopted bucket and prefix limit the objects a Program can name.

## Capabilities and pushdown

| Operation | Installed Source behavior |
| --- | --- |
| Listing scope | GCS receives the configured prefix. An explicit `prefix` on an object listing can narrow that scope. |
| ○ Column pushdown | The listing uses `projection=noAcl`. The Host selects the requested columns from the returned metadata. |
| ○ `WHERE` pushdown | The Host evaluates `name LIKE 'inbound/%'` and other predicates. A `LIKE` expression does not set the request prefix. |
| ○ `ORDER BY`, `LIMIT` pushdown | `maxResults` and `pageToken` control listing pages. The Host applies the Program order and limit. |
| Content reads | A read names the object and generation from the listing. |
| Aggregates, joins | Evaluated on the Host. |

## Preview and reconciliation

○ This section describes the planned write lifecycle.

**Preview.** Metadata updates and deletes are `full_diff`: the Connector
reads the object's metadata, records its generation and metageneration, and
the Preview shows current and new values; the request is sent with
`ifGenerationMatch` and `ifMetagenerationMatch`, so an object changed in
between makes the item `failed` with `conflict`. An UPDATE containing
`storage_class`, including one that also changes metadata, uses one in-place
rewrite of that original generation. It preserves the content and every
unchanged editable property, including applicable security and retention
settings; missing observations are not empty values. Metadata-only UPDATE
keeps its separate PATCH semantics. A rewrite binds both its source and
destination version conditions and never follows a newer object to repair a
conflict. Uploads are `targeted`: the
Preview shows the object name, media type, byte count and content identity
(`crc32c`) that would be written, and the generation it would replace or the
requirement that none exists. Copies and composes preview the sources, the
destination and whether it would be replaced.

**Reconciliation.** The Connector binds each item to the object it writes
and the checksum of the approved content. Every upload, compose and
metadata update carries the request's marker in the object's custom metadata
(`x-goog-meta-actql-request`). A lost reply is reconciled by reading the
destination's metadata for **that marker**; a matching `crc32c` or matching
fields without it are not evidence. A delete leaves no marker, so a lost
reply to a delete stays `unknown`. A
resumable upload keeps its session URI, so an interrupted upload is queried
before anything else. Evidence that does not match the approved identity is
not evidence; the item stays `unknown` and nothing is resent. Operations end
`applied` when GCS confirms the complete original operation. A rewrite may
require several mutating requests under that same operation, including for a
storage-class change or a large copy. Its pending `accepted` outcome requires
the declared, scoped OperationRef and status/reconciliation contract; a native
continuation token alone is not an OperationRef or proof of completion.
Continuation keeps the original request, marker, versions and authorization,
with its finite resources and recovery custody. It is not a read poll or a
resend of the first write. A complete, correlated final response can confirm
the write without a redundant read; missing or uncertain evidence still needs
the original authorized reconciliation path. See Google's [rewrite contract](https://docs.cloud.google.com/storage/docs/json_api/v1/objects/rewrite).

## Limits and cost

- Listing is paged 1,000 objects at a time, within the Program's row limit.
- Contents are bounded by the Program's byte limit; a large object is refused
  rather than partially read. Integrity is checked against the object's
  checksum on every read.
- Uploads above 8 MiB use resumable sessions; a single object may be up to
  5 TiB. `compose` takes at most 32 source objects per call.
- GCS charges per operation class (list and get are class B, create and
  rewrite class A), for storage, and for egress out of the region; the
  Connector's requests are ordinary billed operations.

## Example

Yesterday's uploads:

```sql
FROM gcs.objects
|> WHERE name LIKE 'inbound/%' AND updated >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 1 DAY)
|> SELECT name, size, updated
|> ORDER BY updated DESC;
```

○ Export high-risk accounts as a JSON-lines object:

```sql
SELECT a.id, a.name, risk.value.level AS level, risk.value.reason AS reason
FROM salesforce.accounts AS a
JOIN snowflake.usage_30d AS u ON a.id = u.account_id
|> INFER `model-task:churn-risk.v1`
     INPUT (a.description AS notes, u.active_users, u.trend) AS risk
|> WHERE risk.outcome = 'ok' AND risk.value.level = 'high'
|> SERIALIZE FORMAT JSONL ORDER BY id OPTIONS (name = 'high-risk.jsonl')
|> EFFECT STORE gcs.objects SET (name = 'exports/' || name, content = content, overwrite = TRUE);
```

Read the invoices that arrived as PDFs and let a model extract their fields:

```sql
FROM LIST_FILES(gcs, glob => r'invoices/*.pdf') AS f
|> JOIN gcs.contents AS c ON f.resource = c.resource AND f.version = c.version
|> INFER `model-task:invoice-fields.v1` INPUT (document = c.content) AS inv
|> WHERE inv.outcome = 'ok'
|> SELECT f.path, inv.value.supplier, inv.value.total, inv.value.due_date;
```

○ Move processed inbound files to cold storage:

```sql
FROM gcs.objects
|> WHERE name LIKE 'inbound/processed/%' AND storage_class = 'STANDARD'
|> EFFECT UPDATE gcs.objects ID name SET (storage_class = 'COLDLINE');
```
